import Foundation
import NookBarCore
import Testing

@testable import NookBarPlatform

/// Which running apps NookBar asks NookBarScanner to read (SCAN-04).
@Suite("Running apps")
struct RunningAppsTests {
    private func app(
        _ pid: Int32, _ bundle: String?, _ bundleExtension: String?, _ policy: RunningAppFacts.Policy,
        terminated: Bool = false
    ) -> RunningAppFacts {
        RunningAppFacts(
            processIdentifier: pid, bundleIdentifier: bundle, bundleExtension: bundleExtension, policy: policy,
            name: bundle ?? "tool", isTerminated: terminated)
    }

    @Test("regular and accessory apps of an app bundle, or of none, are read, accessory apps first")
    func targets() throws {
        let apps = [
            app(1, "com.apple.finder", "app", .regular),
            app(2, "com.example.agent", "app", .accessory),
            app(3, "com.apple.WebKit.GPU", "xpc", .accessory),
            app(4, "com.apple.stocks.widget", "appex", .prohibited),
            app(5, nil, nil, .accessory),
            app(6, "com.example.quit", "app", .accessory, terminated: true),
            app(7, "com.apple.MenuBarAgent", "app", .accessory),
            app(8, "com.example.daemon", "app", .prohibited),
            app(9, "com.lucasvu-labs.nookbar", "app", .accessory),
        ]
        let targets = RunningApps.targets(of: apps)
        #expect(targets.map(\.processIdentifier) == [2, 5, 7, 9, 1])
        try #require(targets.count == 5)
        #expect(targets.first?.bundleIdentifier == "com.example.agent")
        #expect(targets.first?.name == "com.example.agent")
        #expect(targets[1].bundleIdentifier == nil)
    }

    @Test("background-only apps, extensions and services are never read", .tags(.negative))
    func neverBackgroundApps() {
        let apps = [
            app(4, "com.apple.stocks.widget", "appex", .prohibited),
            app(8, "com.example.daemon", "app", .prohibited),
            app(3, "com.apple.WebKit.GPU", "xpc", .accessory),
        ]
        #expect(RunningApps.targets(of: apps).isEmpty)
    }

    /// macOS 27.2 lists WebKit's web content process as a UI element with a bundle identifier but no bundle, and its
    /// executable by its name alone (SPEC-FURL-2026-11-20-004, R2.a and R2.b).
    @Test(
        "a process with a bundle identifier but no bundle, as an XPC service is listed, is never read", .tags(.negative)
    )
    func neverServicesWithoutABundle() {
        let apps = [
            app(10, "com.apple.WebKit.WebContent", nil, .accessory),
            app(11, "com.example.service", nil, .regular),
        ]
        #expect(RunningApps.targets(of: apps).isEmpty)
    }

    @Test("a process with neither a bundle nor a bundle identifier is still read, accessory apps first (R2.c)")
    func processesWithNoBundleAtAll() {
        let apps = [
            app(12, "com.example.app", "app", .regular),
            app(13, nil, nil, .accessory),
        ]
        #expect(RunningApps.targets(of: apps).map(\.processIdentifier) == [13, 12])
    }

    /// The running apps a test hands `RunningApps`, and how many times it looked at them.
    @MainActor
    private final class Looks {
        var apps: [RunningAppFacts]
        private(set) var count = 0

        init(_ apps: [RunningAppFacts]) {
            self.apps = apps
        }

        func next() -> [RunningAppFacts] {
            count += 1
            return apps
        }
    }

    /// SEARCH-08 (SPEC-FURL-2026-11-21-005): Quick Search and the secondary bar read the bundles kept at the last look,
    /// which at one call every 200 ms took 12 ms on this Mac's 139 apps.
    @MainActor
    @Test("the bundles of the apps to read are kept at each look and given without another (R2.a, R2.b)")
    func keptBundles() {
        let looks = Looks([app(1, "com.example.a", "app", .accessory), app(2, "com.example.b", "app", .regular)])
        let running = RunningApps(facts: { looks.next() })
        #expect(running.targetBundles == ["com.example.a", "com.example.b"])
        #expect(running.targetBundles == ["com.example.a", "com.example.b"])
        #expect(looks.count == 1)
        looks.apps = [app(1, "com.example.a", "app", .accessory), app(3, "com.example.c", "app", .regular)]
        #expect(running.scanTargets().map(\.processIdentifier) == [1, 3])
        #expect(running.targetBundles == ["com.example.a", "com.example.c"])
        #expect(looks.count == 2)
    }

    @MainActor
    @Test("a change to the list of running apps keeps the new bundles and reports the quit (R2.d)")
    func keptBundlesFollowTheList() {
        let looks = Looks([app(1, "com.example.a", "app", .accessory), app(2, "com.example.b", "app", .regular)])
        let running = RunningApps(facts: { looks.next() })
        var changes: [Bool] = []
        running.onChange = { changes.append($0) }
        looks.apps = [app(1, "com.example.a", "app", .accessory)]
        running.update()
        #expect(running.targetBundles == ["com.example.a"])
        #expect(changes == [false])
        #expect(looks.count == 2)
    }

    @MainActor
    @Test("a service with a bundle identifier but no bundle is never among the kept bundles (R2.c)", .tags(.negative))
    func keptBundlesLeaveOutServices() {
        let looks = Looks([app(10, "com.apple.WebKit.WebContent", nil, .accessory)])
        let running = RunningApps(facts: { looks.next() })
        #expect(running.targetBundles.isEmpty)
        #expect(looks.count == 1)
    }
}
