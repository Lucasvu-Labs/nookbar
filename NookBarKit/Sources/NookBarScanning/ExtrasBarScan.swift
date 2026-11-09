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
/// own trust first and asks nothing while untrusted, starts no read once the deadline has passed, and tells an app
/// that runs no Accessibility server from one that hangs by how long `kAXErrorCannotComplete` took.
public struct ExtrasBarScan<Reader: AccessibilityReading> {
    /// No read starts this long after the scan began.
    public static var deadline: Duration { .milliseconds(500) }
    /// The messaging timeout NookBarScanner sets on every element.
    public static var messagingTimeout: Duration { .milliseconds(100) }
    /// A `kAXErrorCannotComplete` that took at least this long is a hang; a quicker one means no Accessibility server.
    public static var hangThreshold: Duration { messagingTimeout / 2 }

    private let reader: Reader
    private let now: () -> ContinuousClock.Instant

    public init(reader: Reader, now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.reader = reader
        self.now = now
    }

    /// Reads the extras menu bar of each app in `processIdentifiers`, in that order.
    public func scan(_ processIdentifiers: [Int32]) -> ScanReply {
        guard reader.isTrusted() else {
            return ScanReply(
                trusted: false,
                apps: processIdentifiers.map { ScannedApp(processIdentifier: $0, outcome: .notTrusted) })
        }
        let deadline = now().advanced(by: Self.deadline)
        var apps: [ScannedApp] = []
        var room = ScanLimits.maximumElements
        var dropped = 0
        for (index, pid) in processIdentifiers.enumerated() {
            let read = read(pid, deadline: deadline, room: &room, dropped: &dropped)
            switch read {
            case .done(let app):
                apps.append(app)
            case .deadlinePassed:
                return ScanReply(
                    trusted: true,
                    apps: apps
                        + processIdentifiers[index...].map { ScannedApp(processIdentifier: $0, outcome: .notReached) },
                    droppedElements: dropped)
            case .apiDisabled:
                guard reader.isTrusted() else {
                    // Accessibility was turned off while the scan ran.
                    return ScanReply(
                        trusted: false,
                        apps: apps
                            + processIdentifiers[index...].map {
                                ScannedApp(processIdentifier: $0, outcome: .notTrusted)
                            },
                        droppedElements: dropped)
                }
                apps.append(ScannedApp(processIdentifier: pid, outcome: .refused))
            }
        }
        return ScanReply(trusted: true, apps: apps, droppedElements: dropped)
    }

    /// How reading one app ended.
    private enum AppRead {
        case done(ScannedApp)
        /// The deadline passed before or while the app was read; nothing of it is kept.
        case deadlinePassed
        /// The app answered `kAXErrorAPIDisabled`.
        case apiDisabled
    }

    private func read(_ pid: Int32, deadline: ContinuousClock.Instant, room: inout Int, dropped: inout Int) -> AppRead {
        func app(_ outcome: ScannerOutcome, _ elements: [ScannedElement] = []) -> AppRead {
            .done(ScannedApp(processIdentifier: pid, outcome: outcome, elements: elements))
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
        for child in children {
            guard room > 0 else {
                // The reply is full: the rest is counted, not read.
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
                room -= 1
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
        return app(.read, elements)
    }
}
