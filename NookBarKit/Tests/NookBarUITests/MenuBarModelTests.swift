import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Each scan's trigger, decision and whether the main display's menu bar was on screen, as `onScan` gives them.
private final class Scans {
    var triggers: [ScanTrigger] = []
    var decisions: [LayoutSaveGate.Decision] = []
    var onScreen: [Bool] = []
}

/// The apps to scan, noting whether each list was asked for on the main thread, as `RunningApps` needs.
private final class ThreadCheckingApps: FakeRunningApps {
    var threads: [Bool] = []

    override func scanTargets() -> [ScanTarget] {
        threads.append(Thread.isMainThread)
        return super.scanTargets()
    }
}

/// Reading the menu bar for Settings › Menu Bar (R4 to R9), with a fake scanner and a clock that each sleep moves on.
@Suite("Menu bar model")
struct MenuBarModelTests {
    /// Waits up to `seconds` for `condition`, checking every 10 ms.
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
        while ContinuousClock.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func record(_ model: MenuBarModel) -> Scans {
        let scans = Scans()
        model.onScan = { trigger, _, onScreen, decision in
            scans.triggers.append(trigger)
            scans.decisions.append(decision)
            scans.onScreen.append(onScreen)
        }
        return scans
    }

    @Test("launch reads the bar and holds while it settles; the settle scan 25 s later may record it")
    func launchThenSettle() async {
        let permissions = PermissionsModel.fake(checker: FakePermissionChecker(granted: [.accessibility]))
        permissions.refresh()
        let scanner = FakeScanner([.success(MenuBarFixture.named)])
        let model = MenuBarModel.fake(scanner: scanner, permissions: permissions)
        let scans = record(model)
        model.note(.launch)
        #expect(await wait { scans.triggers == [.launch, .settle] })
        #expect(scans.decisions == [.hold([.unsettled]), .record])
        #expect(model.decision == .record)
        #expect(model.scannerState == .answered)
        #expect(permissions.scannerTrust == .trusted)
        #expect(scanner.scans.first == MenuBarFixture.targets)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(scans.triggers.count == 2)
    }

    @Test("every scan, the settle scan after its wait included, runs on the main thread", .tags(.negative))
    func mainThread() async {
        let apps = ThreadCheckingApps()
        let model = MenuBarModel.fake(apps: apps)
        var threads: [Bool] = []
        model.onScan = { _, _, _, _ in threads.append(Thread.isMainThread) }
        model.note(.launch)
        #expect(await wait { threads.count == 2 })
        #expect(threads == [true, true])
        #expect(apps.threads == [true, true])
    }

    @Test(
        "with the real clock and sleep, the scan after the 500 ms app window runs on the main thread", .tags(.negative))
    func mainThreadWithRealSleep() async {
        let apps = ThreadCheckingApps()
        let model = MenuBarModel(
            scanner: FakeScanner([.success(MenuBarFixture.named)]), apps: apps, windows: FakeMenuBarWindows(),
            permissions: .fake())
        var threads: [Bool] = []
        model.onScan = { _, _, _, _ in threads.append(Thread.isMainThread) }
        model.note(.appsChanged(launched: false))
        #expect(await wait { threads.count == 1 })
        #expect(threads == [true])
        #expect(apps.threads == [true])
    }

    @Test("ten apps quitting together make one scan, then the settle scan", .tags(.negative))
    func appsWindow() async {
        let model = MenuBarModel.fake()
        let scans = record(model)
        for _ in 0..<10 {
            model.note(.appsChanged(launched: false))
        }
        #expect(await wait { scans.triggers == [.appsQuit, .settle] })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(scans.triggers.count == 2)
    }

    @Test("Read Again reads the bar at once")
    func readAgain() async {
        let model = MenuBarModel.fake()
        let scans = record(model)
        model.readAgain()
        #expect(await wait { scans.triggers.first == .readAgain })
    }

    @Test(
        "a scanner that stops answering leaves the last complete reading, marked stale, no decision, and one line",
        .tags(.negative))
    func staleWhenNotAnswering() async {
        let scanner = FakeScanner([.success(MenuBarFixture.named), .failure(FakeScanner.Failure())])
        let model = MenuBarModel.fake(scanner: scanner)
        var notAnswering = 0
        model.onNotAnswering = { _, _ in notAnswering += 1 }
        model.note(.launch)
        #expect(await wait { model.scannerState == .notAnswering && scanner.scans.count == 3 })
        #expect(model.isStale)
        #expect(model.shown?.scan == MenuBarFixture.named)
        #expect(model.shown == model.lastComplete)
        #expect(model.decision == nil)
        #expect(notAnswering == 1)
    }

    @Test("after three failed scans NookBar stops scanning on its own until an app opens", .tags(.negative))
    func pauses() async {
        let scanner = FakeScanner([])
        let model = MenuBarModel.fake(scanner: scanner)
        var notAnswering = 0
        var pauses = 0
        model.onNotAnswering = { _, _ in notAnswering += 1 }
        model.onPause = { pauses += 1 }
        model.note(.launch)
        #expect(await wait { scanner.scans.count == 2 })
        model.note(.appsChanged(launched: false))
        #expect(await wait { pauses == 1 })
        #expect(scanner.scans.count == 3)
        model.note(.appsChanged(launched: false))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(scanner.scans.count == 3)
        #expect(notAnswering == 1)
        model.note(.appsChanged(launched: true))
        #expect(await wait { scanner.scans.count == 4 })
    }

    @Test("with the main display's menu bar off screen the decision holds", .tags(.negative))
    func menuBarHidden() async {
        let windows = FakeMenuBarWindows()
        windows.mainMenuBarOnScreen = false
        let model = MenuBarModel.fake(windows: windows)
        let scans = record(model)
        model.readAgain()
        #expect(await wait { !scans.decisions.isEmpty })
        #expect(scans.onScreen.first == false)
        #expect(!model.mainMenuBarOnScreen)
        guard case .hold(let reasons) = scans.decisions.first else {
            Issue.record("the decision recorded with the menu bar off screen")
            return
        }
        #expect(reasons.contains(.menuBarHidden))
    }

    @Test("the rows follow the bar left to right with each item's kind")
    func rows() async {
        let model = MenuBarModel.fake(scanner: FakeScanner([.success(MenuBarFixture.unnamed)]))
        model.readAgain()
        #expect(await wait { model.reading != nil })
        #expect(
            model.rows == [
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar),
                MenuBarRow(appName: "Example Notes", itemName: nil, kind: .named),
                MenuBarRow(appName: "Example Stats", itemName: nil, kind: .unnamed),
                MenuBarRow(appName: "Example Stats", itemName: nil, kind: .unnamed),
                MenuBarRow(appName: "MenuBarAgent", itemName: nil, kind: .system),
            ])
    }

    @Test("an item of an app that lists several shows its own name")
    func namedRows() async {
        let model = MenuBarModel.fake(scanner: FakeScanner([.success(MenuBarFixture.named)]))
        model.readAgain()
        #expect(await wait { model.reading != nil })
        #expect(model.rows.map(\.itemName) == [nil, nil, "CPU", "Memory", nil])
        #expect(model.rows.map(\.kind) == [.nookBar, .named, .named, .named, .system])
    }

    @Test(
        "an untrusted scanner gives no rows and no settle scan, and Accessibility reads not allowed", .tags(.negative))
    func untrusted() async {
        let permissions = PermissionsModel.fake(checker: FakePermissionChecker(granted: [.accessibility]))
        permissions.refresh()
        let scanner = FakeScanner([.success(MenuBarFixture.untrusted)])
        let model = MenuBarModel.fake(scanner: scanner, permissions: permissions)
        model.note(.launch)
        #expect(await wait { model.reading != nil })
        #expect(model.rows.isEmpty)
        #expect(permissions.state(of: .accessibility) == .revoked)
        #expect(permissions.scannerLacksAccessibility)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(scanner.scans.count == 1)
    }

    @Test("a grant seen while a window shows Accessibility as not allowed reads the bar within 1.5 s")
    func grantScans() async {
        let checker = FakePermissionChecker()
        let permissions = PermissionsModel(
            checker: checker, requester: FakePermissionRequester(), systemSettings: FakeSystemSettings(),
            store: FakeSettingsStore(), watchInterval: .milliseconds(20))
        let model = MenuBarModel.fake(permissions: permissions)
        let scans = record(model)
        permissions.onAccessibilityGranted = { model.note(.accessibilityGranted) }
        permissions.refresh()
        permissions.setWatching(true, for: .settings)
        checker.granted = [.accessibility]
        #expect(await wait(seconds: 1.5) { scans.triggers.first == .accessibilityGranted })
    }
}

/// Which windows on screen read Accessibility every second (R9).
@Suite("Accessibility watch of the windows")
struct WindowWatchTests {
    @Test("Settings on screen at Menu Bar or Permissions reads Accessibility every second, and nowhere else")
    func settings() {
        let store = FakeSettingsStore()
        let model = SettingsModel(
            store: store,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: store), loginItem: .fake(), menuBar: .fake())
        model.permissions.refresh()
        model.select(.menuBar)
        #expect(!model.permissions.isWatching)
        model.windowVisibilityChanged(true)
        #expect(model.permissions.isWatching)
        model.select(.general)
        #expect(!model.permissions.isWatching)
        model.select(.permissions)
        #expect(model.permissions.isWatching)
        model.windowVisibilityChanged(false)
        #expect(!model.permissions.isWatching)
    }

    @Test("the welcome window on screen at its permissions step reads Accessibility every second")
    func welcome() {
        let store = FakeSettingsStore()
        let permissions = PermissionsModel.fake(store: store)
        permissions.refresh()
        let model = WelcomeModel(store: store, permissions: permissions, loginItem: .fake())
        model.show(.permissions)
        model.windowVisibilityChanged(true)
        #expect(permissions.isWatching)
        model.next()
        #expect(!permissions.isWatching)
        model.back()
        #expect(permissions.isWatching)
        model.windowVisibilityChanged(false)
        #expect(!permissions.isWatching)
    }
}
