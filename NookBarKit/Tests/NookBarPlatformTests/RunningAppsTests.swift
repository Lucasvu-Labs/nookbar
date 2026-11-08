import Foundation
import NookBarCore
import NookBarPlatform
import Testing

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
}
