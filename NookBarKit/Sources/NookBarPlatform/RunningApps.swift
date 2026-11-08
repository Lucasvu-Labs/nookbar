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
    private var known: Set<Int32>
    private var observation: NSKeyValueObservation?

    /// Called on the main thread when the set of apps it would scan changes, with whether an app opened (`true`) or
    /// apps only quit (`false`).
    public var onChange: ((_ launched: Bool) -> Void)?

    public init() {
        known = Set(Self.targets(of: Self.facts()).map(\.processIdentifier))
        // AppKit changes `runningApplications` on the main run loop, so the observer runs on the main thread.
        observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.update()
            }
        }
    }

    private func update() {
        let now = Set(Self.targets(of: Self.facts()).map(\.processIdentifier))
        let launched = !now.subtracting(known).isEmpty
        let quit = !known.subtracting(now).isEmpty
        known = now
        if launched || quit {
            onChange?(launched)
        }
    }

    public func scanTargets() -> [ScanTarget] {
        Self.targets(of: Self.facts())
    }

    /// The apps to scan: regular and accessory apps that run, whose bundle is an app or that have none, accessory apps
    /// first, since menu bar apps are; background-only apps, app extensions and XPC services show no status item.
    nonisolated public static func targets(of apps: [RunningAppFacts]) -> [ScanTarget] {
        let scanned = apps.filter { app in
            !app.isTerminated && app.policy != .prohibited
                && (app.bundleExtension == nil || app.bundleExtension == "app")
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
