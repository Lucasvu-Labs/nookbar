import ApplicationServices
import Foundation
import NookBarScannerInterface

/// An Accessibility call's answer: its value, or the error macOS returned.
public enum AccessibilityAnswer<Value> {
    case value(Value)
    case error(AXError)
}

/// What NookBarScanner reads of one element of an extras menu bar.
public struct ElementAttributes: Equatable, Sendable {
    public var identifier: String?
    public var title: String?
    public var description: String?
    public var frame: ElementFrame?

    public init(identifier: String? = nil, title: String? = nil, description: String? = nil, frame: ElementFrame? = nil)
    {
        self.identifier = identifier
        self.title = title
        self.description = description
        self.frame = frame
    }
}

/// The Accessibility calls a scan makes (SCAN-01): `SystemAccessibility` makes them, and tests stand in for apps.
/// Every call is a read; nothing here presses, moves or changes an element.
public protocol AccessibilityReading {
    associatedtype Element

    /// Whether this process is trusted for Accessibility, read with the check that never prompts.
    func isTrusted() -> Bool
    /// The extras menu bar of the app with this process ID.
    func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<Element>
    /// The menu bar of the app with this process ID: its own menus, Apple's menu first (R8).
    func menuBar(of processIdentifier: Int32) -> AccessibilityAnswer<Element>
    /// The items of an extras menu bar.
    func children(of bar: Element) -> AccessibilityAnswer<[Element]>
    /// An item's identifier, title, description and frame, in one call.
    func attributes(of element: Element) -> AccessibilityAnswer<ElementAttributes>
}

extension AccessibilityReading {
    /// A reader that knows no menu bars, as the scan's own tests are: every app shows none.
    public func menuBar(of processIdentifier: Int32) -> AccessibilityAnswer<Element> {
        .error(.noValue)
    }
}

/// One scan of the extras menu bars of the apps NookBar asks about (SCAN-01, SCAN-02, SCAN-04, SCAN-06): it reads its
/// own trust first and asks nothing while untrusted, reads up to four apps at once, starts no read once the deadline has
/// passed, and tells an app that runs no Accessibility server from one that hangs by how long `kAXErrorCannotComplete`
/// took. Its workers run on other threads, so the reader's type must be one whose metatype may cross to them.
public struct ExtrasBarScan<Reader: AccessibilityReading & SendableMetatype> {
    /// No read starts this long after the scan began.
    public static var deadline: Duration { .milliseconds(500) }
    /// The messaging timeout NookBarScanner sets on every element.
    public static var messagingTimeout: Duration { .milliseconds(100) }
    /// A `kAXErrorCannotComplete` that took at least this long is a hang; a quicker one means no Accessibility server.
    public static var hangThreshold: Duration { messagingTimeout / 2 }
    /// The most apps a scan reads at once (SPEC-FURL-2026-11-22-005). An app's first answer to a new NookBarScanner waits
    /// for its check of the service's trust, 3 to 15 ms, so a launch scan of 50 apps one at a time took most of the
    /// deadline; four at once took a quarter of the time with no read slower, eight made every read slower.
    public static var concurrentReads: Int { 4 }

    private let reader: Reader
    private let now: () -> ContinuousClock.Instant
    private let readsAtOnce: Int

    /// With `readsAtOnce` above 1, the reader and `now` are called from several threads at once, as `SystemAccessibility`
    /// and the system's clock allow; with 1, only from the thread that calls `scan(_:)`.
    public init(
        reader: Reader, now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        readsAtOnce: Int = concurrentReads
    ) {
        self.reader = reader
        self.now = now
        self.readsAtOnce = max(readsAtOnce, 1)
    }

    /// Reads the extras menu bar of each app in `processIdentifiers`, up to `readsAtOnce` apps at a time and each app's
    /// bar and items in turn, and answers with the apps in that order.
    public func scan(_ processIdentifiers: [Int32]) -> ScanReply {
        guard reader.isTrusted() else {
            return ScanReply(
                trusted: false,
                apps: processIdentifiers.map { ScannedApp(processIdentifier: $0, outcome: .notTrusted) })
        }
        let work = Work(scan: self, processIdentifiers: processIdentifiers, deadline: now().advanced(by: Self.deadline))
        let workers = min(readsAtOnce, processIdentifiers.count)
        // Each worker on a thread of its own, not `concurrentPerform`: that runs no more at once than the Mac has active
        // processors, three on a small virtual machine, while these workers mostly wait for other apps to answer.
        let group = DispatchGroup()
        for _ in 1..<max(workers, 1) {
            DispatchQueue.global(qos: .userInitiated).async(group: group) { work.run() }
        }
        work.run()
        group.wait()
        return work.reply()
    }

    /// How reading one app ended.
    private enum AppRead {
        /// Its outcome and the elements read, and how many more elements it listed past the reply's cap.
        case done(ScannedApp, dropped: Int)
        /// The deadline passed before or while the app was read; nothing of it is kept.
        case deadlinePassed
        /// The app answered `kAXErrorAPIDisabled`.
        case apiDisabled
    }

    /// One scan's apps, which its workers share: each worker takes the next app not yet read, so the apps start in the
    /// order asked, and reads it whole. A worker that finds the scanner's trust gone lets no worker take another app; the
    /// apps already being read finish. `reply()` then puts the apps back in the order asked.
    private final class Work: @unchecked Sendable {
        // Unchecked: the reader and the clock are called from every worker, which `init(reader:now:readsAtOnce:)` asks of
        // them, and everything else the workers share is behind `lock`.
        private let scan: ExtrasBarScan
        private let processIdentifiers: [Int32]
        private let deadline: ContinuousClock.Instant
        private let lock = NSLock()
        private var next = 0
        private var reads: [AppRead?]
        /// The first app, in the order asked, at which a worker found the scanner's trust gone.
        private var trustLostAt: Int?

        init(scan: ExtrasBarScan, processIdentifiers: [Int32], deadline: ContinuousClock.Instant) {
            self.scan = scan
            self.processIdentifiers = processIdentifiers
            self.deadline = deadline
            reads = Array(repeating: nil, count: processIdentifiers.count)
        }

        /// Reads apps until none is left or the trust is gone.
        func run() {
            while let index = take() {
                let pid = processIdentifiers[index]
                var read = scan.read(pid, deadline: deadline)
                if case .apiDisabled = read {
                    guard scan.reader.isTrusted() else {
                        // Accessibility was turned off while the scan ran.
                        lock.withLock { trustLostAt = min(trustLostAt ?? index, index) }
                        return
                    }
                    read = .done(ScannedApp(processIdentifier: pid, outcome: .refused), dropped: 0)
                }
                lock.withLock { reads[index] = read }
            }
        }

        /// The apps in the order asked, with the reply's cap on elements kept in that order. From the app at which the
        /// trust was found gone on, every app is not trusted; an app the deadline cut, or that no worker took, is not
        /// reached.
        func reply() -> ScanReply {
            let (reads, trustLostAt) = lock.withLock { (self.reads, self.trustLostAt) }
            var apps: [ScannedApp] = []
            var room = ScanLimits.maximumElements
            var dropped = 0
            for (index, pid) in processIdentifiers.enumerated() {
                if let trustLostAt, index >= trustLostAt {
                    return ScanReply(
                        trusted: false,
                        apps: apps
                            + processIdentifiers[index...].map {
                                ScannedApp(processIdentifier: $0, outcome: .notTrusted)
                            },
                        droppedElements: dropped)
                }
                guard case .done(let app, let listedPastCap) = reads[index] else {
                    apps.append(ScannedApp(processIdentifier: pid, outcome: .notReached))
                    continue
                }
                let kept = Array(app.elements.prefix(room))
                room -= kept.count
                dropped += app.elements.count - kept.count + listedPastCap
                apps.append(ScannedApp(processIdentifier: pid, outcome: app.outcome, elements: kept))
            }
            return ScanReply(trusted: true, apps: apps, droppedElements: dropped)
        }

        /// The next app to read, none once every app is taken or the trust is gone.
        private func take() -> Int? {
            lock.withLock {
                guard trustLostAt == nil, next < processIdentifiers.count else { return nil }
                defer { next += 1 }
                return next
            }
        }
    }

    private func read(_ pid: Int32, deadline: ContinuousClock.Instant) -> AppRead {
        func app(_ outcome: ScannerOutcome, _ elements: [ScannedElement] = [], dropped: Int = 0) -> AppRead {
            .done(ScannedApp(processIdentifier: pid, outcome: outcome, elements: elements), dropped: dropped)
        }
        guard now() < deadline else { return .deadlinePassed }
        let barStart = now()
        let bar: Reader.Element
        switch reader.extrasBar(of: pid) {
        case .value(let element):
            bar = element
        case .error(.apiDisabled):
            return .apiDisabled
        case .error(.cannotComplete):
            return app(barStart.duration(to: now()) >= Self.hangThreshold ? .timedOut : .noExtrasBar)
        case .error(.noValue), .error(.attributeUnsupported), .error(.notImplemented), .error(.invalidUIElement):
            return app(.noExtrasBar)
        case .error:
            return app(.failed)
        }

        guard now() < deadline else { return .deadlinePassed }
        let childrenStart = now()
        let children: [Reader.Element]
        switch reader.children(of: bar) {
        case .value(let list):
            children = list
        case .error(.noValue), .error(.attributeUnsupported):
            children = []
        case .error(.invalidUIElement):
            return app(.noExtrasBar)
        case .error(.apiDisabled):
            return .apiDisabled
        case .error(.cannotComplete):
            return app(childrenStart.duration(to: now()) >= Self.hangThreshold ? .timedOut : .failed)
        case .error:
            return app(.failed)
        }

        var elements: [ScannedElement] = []
        var dropped = 0
        for child in children {
            guard elements.count < ScanLimits.maximumElements else {
                // No reply holds more of one app: the rest is counted, not read. `Work.reply()` caps the apps together.
                dropped += 1
                continue
            }
            guard now() < deadline else { return .deadlinePassed }
            let start = now()
            switch reader.attributes(of: child) {
            case .value(let attributes):
                elements.append(
                    ScannedElement(
                        identifier: attributes.identifier, title: attributes.title,
                        itemDescription: attributes.description, frame: attributes.frame))
            case .error(.invalidUIElement):
                // The item went away while the scan ran.
                continue
            case .error(.apiDisabled):
                return .apiDisabled
            case .error(.cannotComplete):
                return app(start.duration(to: now()) >= Self.hangThreshold ? .timedOut : .failed)
            case .error:
                return app(.failed)
            }
        }
        return app(.read, elements, dropped: dropped)
    }
}
