import AppKit
import NookBarCore

/// What NookBar needs to know of a running app to decide whether to scan it.
public struct RunningAppFacts: Sendable {
    public enum Policy: Sendable {
        case regular
        case accessory
        case prohibited
    }

    public var processIdentifier: Int32
    public var bundleIdentifier: String?
    /// The extension of the bundle's file name, such as `app` or `xpc`; nil without a bundle.
    public var bundleExtension: String?
    public var policy: Policy
    public var name: String
    public var isTerminated: Bool

    public init(
        processIdentifier: Int32, bundleIdentifier: String?, bundleExtension: String?, policy: Policy, name: String,
        isTerminated: Bool = false
    ) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.bundleExtension = bundleExtension
        self.policy = policy
        self.name = name
        self.isTerminated = isTerminated
    }
}

/// The running apps NookBar asks NookBarScanner to read, and the changes to them (SCAN-04, SCAN-08). macOS posts no
/// launch or terminate notification of NSWorkspace for an app that is a UI element, as menu bar apps are, so this
/// watches `runningApplications` with key-value observing, as its documentation advises, and calls `onChange` when
/// the set of apps it would scan changes.
@MainActor
public final class RunningApps: RunningAppsListing {
    private var known: Set<Int32> = []
    private var observation: NSKeyValueObservation?
    /// The rules' app events (slice 9): what ran at the last look, and who hears of changes, while started.
    var bundles: [Int32: String] = [:]
    var appEventHandler: (@MainActor (AppEvent) -> Void)?
    var activationObserver: (any NSObjectProtocol)?

    /// Called on the main thread when the set of apps it would scan changes, with whether an app opened (`true`) or
    /// apps only quit (`false`).
    public var onChange: ((_ launched: Bool) -> Void)?
    /// What a look at the running apps reads: `NSWorkspace` in the app, a list of the test's own in tests.
    private let readFacts: @MainActor () -> [RunningAppFacts]
    /// The bundle identifiers of the apps the last look found to read: at start, at each change to the list of running
    /// apps and at each `scanTargets()`. A look reads every app's facts, about 12 ms for 139 apps once the run loop has
    /// turned since the last one, so Quick Search and the secondary bar read this instead (SEARCH-08,
    /// SPEC-FURL-2026-11-21-005).
    public private(set) var targetBundles: Set<String> = []

    public convenience init() {
        self.init(facts: { RunningApps.facts() })
    }

    init(facts: @escaping @MainActor () -> [RunningAppFacts]) {
        readFacts = facts
        known = Set(look().map(\.processIdentifier))
        // AppKit changes `runningApplications` on the main run loop, so the observer runs on the main thread.
        observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.update()
            }
        }
    }

    /// A change to the list of running apps: looks again first, so that the rules' app events and `onChange` find the
    /// new bundles kept (R2.d of SPEC-FURL-2026-11-21-005).
    func update() {
        let now = Set(look().map(\.processIdentifier))
        reportAppEvents()
        let launched = !now.subtracting(known).isEmpty
        let quit = !known.subtracting(now).isEmpty
        known = now
        if launched || quit {
            onChange?(launched)
        }
    }

    public func scanTargets() -> [ScanTarget] {
        look()
    }

    /// The apps to read now, whose bundles it keeps.
    private func look() -> [ScanTarget] {
        let targets = Self.targets(of: readFacts())
        targetBundles = Set(targets.compactMap(\.bundleIdentifier))
        return targets
    }

    /// The apps to scan: regular and accessory apps that run, whose bundle is an app or that have none, accessory apps
    /// first, since menu bar apps are; background-only apps, app extensions and XPC services show no status item. A
    /// process with no bundle but a bundle identifier is an XPC service that Launch Services knows by its identifier
    /// alone, as macOS 27.2 lists WebKit's web content process: one that WebKit suspended timed out on every scan
    /// (SCAN-04, SPEC-FURL-2026-11-20-004).
    nonisolated public static func targets(of apps: [RunningAppFacts]) -> [ScanTarget] {
        let scanned = apps.filter { app in
            !app.isTerminated && app.policy != .prohibited
                && (app.bundleExtension == "app" || (app.bundleExtension == nil && app.bundleIdentifier == nil))
        }
        let ordered = scanned.filter { $0.policy == .accessory } + scanned.filter { $0.policy == .regular }
        return ordered.map { app in
            ScanTarget(processIdentifier: app.processIdentifier, bundleIdentifier: app.bundleIdentifier, name: app.name)
        }
    }

    private static func facts() -> [RunningAppFacts] {
        NSWorkspace.shared.runningApplications.map { app in
            let policy: RunningAppFacts.Policy =
                switch app.activationPolicy {
                case .regular: .regular
                case .accessory: .accessory
                default: .prohibited
                }
            return RunningAppFacts(
                processIdentifier: app.processIdentifier, bundleIdentifier: app.bundleIdentifier,
                bundleExtension: app.bundleURL?.pathExtension, policy: policy,
                name: app.localizedName ?? app.bundleIdentifier ?? "", isTerminated: app.isTerminated)
        }
    }
}

/// The app events rules watch (RULE-02, D6 of slice 9): launches and quits by bundle from the same key-value
/// observing, and the app in front from the workspace's activation notification, observed only while started.
extension RunningApps: AppEventsWatching {
    public func startAppEvents(_ handler: @escaping @MainActor (AppEvent) -> Void) -> String? {
        stopAppEvents()
        appEventHandler = handler
        bundles = Self.bundles()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundle = app?.bundleIdentifier
            MainActor.assumeIsolated { handler(.activated(bundle)) }
        }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    public func stopAppEvents() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
        appEventHandler = nil
    }

    /// The launches and quits between two lists of running apps, by process ID: quits first, each list in process order.
    nonisolated public static func appEvents(before: [Int32: String], after: [Int32: String]) -> [AppEvent] {
        let quit = before.keys.filter { after[$0] == nil }.sorted().compactMap { before[$0].map(AppEvent.quit) }
        let launched = after.keys.filter { before[$0] == nil }.sorted().compactMap { after[$0].map(AppEvent.launched) }
        return quit + launched
    }

    /// Every running app with a bundle identifier, by process ID.
    static func bundles() -> [Int32: String] {
        var bundles: [Int32: String] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            if let bundle = app.bundleIdentifier {
                bundles[app.processIdentifier] = bundle
            }
        }
        return bundles
    }

    /// Reports the launches and quits since the last look, while app events are started.
    func reportAppEvents() {
        guard let appEventHandler else { return }
        let now = Self.bundles()
        let events = Self.appEvents(before: bundles, after: now)
        bundles = now
        for event in events {
            appEventHandler(event)
        }
    }
}
