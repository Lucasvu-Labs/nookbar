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

/// NookBarScanner for a test whose first scan must still run when the next events come: that scan waits until
/// `release()`, and later ones answer at once.
private final class HeldScanner: ScannerConnecting, @unchecked Sendable {
    private let lock = NSLock()
    private let reply: MenuBarScan
    private var held: CheckedContinuation<Void, Never>?
    private var holdsNext = true
    private var count = 0

    init(reply: MenuBarScan) {
        self.reply = reply
    }

    var scans: Int { lock.withLock { count } }
    var isHolding: Bool { lock.withLock { held != nil } }

    func version() async throws -> String { "1.0 (1)" }

    func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
        let hold = lock.withLock {
            count += 1
            defer { holdsNext = false }
            return holdsNext
        }
        if hold {
            await withCheckedContinuation { continuation in
                lock.withLock { held = continuation }
            }
        }
        return reply
    }

    func release() {
        lock.withLock {
            held?.resume()
            held = nil
        }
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
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.alwaysHiddenDivider)),
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.hiddenDivider)),
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.icon)),
                MenuBarRow(appName: "Example Notes", itemName: nil, kind: .named),
                MenuBarRow(appName: "Example Stats", itemName: nil, kind: .unnamed),
                MenuBarRow(appName: "Example Stats", itemName: nil, kind: .unnamed),
                MenuBarRow(appName: "MenuBarAgent", itemName: nil, kind: .system, locked: true),
            ])
    }

    @Test("NookBar's dividers and extensions are named by what they are, and locked items show a lock")
    func controlRows() async {
        let model = MenuBarModel.fake(scanner: FakeScanner([.success(MenuBarFixture.collapsedWithClock)]))
        model.readAgain()
        #expect(await wait { model.reading != nil })
        #expect(
            model.rows == [
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.alwaysHiddenDivider)),
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.hiddenDivider)),
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.hiddenExtension)),
                MenuBarRow(appName: "NookBar", itemName: nil, kind: .nookBar(.icon)),
                MenuBarRow(appName: "Example Notes", itemName: nil, kind: .named),
                MenuBarRow(
                    appName: "Control Center", itemName: "com.apple.menuextra.clock", kind: .named, locked: true),
                MenuBarRow(
                    appName: "Control Center", itemName: "com.apple.menuextra.controlcenter", kind: .named,
                    locked: true),
            ])
    }

    @Test(
        "a scan that begins or ends while a zone is collapsed or changing holds with zones collapsed", .tags(.negative))
    func zonesCollapsedWhileReading() async {
        var shown = false
        let model = MenuBarModel.fake(zonesShown: { shown })
        let scans = record(model)
        model.readAgain()
        #expect(await wait { !scans.decisions.isEmpty })
        #expect(model.reading?.zonesShown == false)
        guard case .hold(let reasons) = scans.decisions.first else {
            Issue.record("a decision recorded while a zone was collapsed")
            return
        }
        #expect(reasons.contains(.zonesCollapsed))
        shown = true
        let before = scans.decisions.count
        model.readAgain()
        #expect(await wait { scans.decisions.count > before })
        #expect(model.reading?.zonesShown == true)
        if case .hold(let later) = scans.decisions.last {
            #expect(!later.contains(.zonesCollapsed))
        }
    }

    @Test("the launch's scan, replaced while another scan runs, ends the launch when the scan that replaced it ends")
    func launchScanReplaced() async {
        let scanner = HeldScanner(reply: MenuBarFixture.named)
        let time = FakeTime()
        let model = MenuBarModel(
            scanner: scanner, apps: FakeRunningApps(), windows: FakeMenuBarWindows(), permissions: .fake(),
            now: { time.now() }, date: { Date(timeIntervalSince1970: 1_800_000_000) },
            sleep: { try await time.sleep($0) })
        var endedAfterScans: [Int] = []
        model.onLaunchScanEnded = { endedAfterScans.append(scanner.scans) }
        model.readAgain()
        #expect(await wait { scanner.isHolding })
        model.note(.launch)
        model.readAgain()
        scanner.release()
        #expect(await wait { endedAfterScans.count == 1 })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(endedAfterScans == [2])
    }

    @Test("a launch noted while scanning is paused, or whose scan fails, still ends", .tags(.negative))
    func launchWhilePausedOrFailing() async {
        let scanner = FakeScanner([])
        let model = MenuBarModel.fake(scanner: scanner)
        var ended = 0
        var pauses = 0
        model.onLaunchScanEnded = { ended += 1 }
        model.onPause = { pauses += 1 }
        model.readAgain()
        #expect(await wait { scanner.scans.count == 2 })
        model.note(.appsChanged(launched: false))
        #expect(await wait { pauses == 1 })
        model.note(.launch)
        #expect(await wait { ended == 1 })
        // A launch scans even while scanning is paused, and its scan failing ends it.
        #expect(scanner.scans.count >= 4)
        let failing = MenuBarModel.fake(scanner: FakeScanner([]))
        var failed = 0
        failing.onLaunchScanEnded = { failed += 1 }
        failing.note(.launch)
        #expect(await wait { failed == 1 })
    }

    /// A launch scan that NookBarScanner's 500 ms deadline cut short: Example Stats was not reached, so its two items are
    /// missing (R9 of SPEC-FURL-2026-11-20-003).
    private static let cutShort = MenuBarScan(
        trusted: true,
        apps: MenuBarFixture.targets.enumerated().map { index, target in
            AppScan(target: target, outcome: index == 3 ? .notReached : .read)
        },
        items: MenuBarFixture.named.items.filter {
            $0.reading.bundleIdentifier != MenuBarFixture.targets[3].bundleIdentifier
        },
        duration: .milliseconds(500))

    @Test("R9.a of SPEC-FURL-2026-11-20-003: a launch scan the deadline cut short ends the launch with its retry")
    func launchCutShortEndsWithItsRetry() async {
        let scanner = FakeScanner([.success(Self.cutShort), .success(MenuBarFixture.named)])
        let model = MenuBarModel.fake(scanner: scanner)
        var endedAfterScans: [Int] = []
        model.onLaunchScanEnded = { endedAfterScans.append(scanner.scans.count) }
        model.note(.launch)
        #expect(await wait { endedAfterScans.count == 1 })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(endedAfterScans == [2])
        #expect(model.lastComplete?.scan.items.count == MenuBarFixture.named.items.count)
    }

    /// A launch scan in which Example Stats answered only after the timeout, as an app's first answer to a new
    /// NookBarScanner can: its two items are missing (R2 of SPEC-FURL-2026-11-22-005).
    private static let timedOut = MenuBarScan(
        trusted: true,
        apps: MenuBarFixture.targets.enumerated().map { index, target in
            AppScan(target: target, outcome: index == 3 ? .timedOut : .read)
        },
        items: MenuBarFixture.named.items.filter {
            $0.reading.bundleIdentifier != MenuBarFixture.targets[3].bundleIdentifier
        },
        duration: .milliseconds(200))

    @Test("R2.d of SPEC-FURL-2026-11-22-005: a launch scan with an app timed out ends the launch with its retry")
    func launchWithAnAppTimedOutEndsWithItsRetry() async {
        let scanner = FakeScanner([.success(Self.timedOut), .success(MenuBarFixture.named)])
        let model = MenuBarModel.fake(scanner: scanner)
        var endedAfterScans: [Int] = []
        model.onLaunchScanEnded = { endedAfterScans.append(scanner.scans.count) }
        model.note(.launch)
        #expect(await wait { endedAfterScans.count == 1 })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(endedAfterScans == [2])
        #expect(model.lastComplete?.scan.items.count == MenuBarFixture.named.items.count)
    }

    @Test(
        "R9.b of SPEC-FURL-2026-11-20-003: a complete launch scan, or one with no reply, ends the launch at once",
        .tags(.negative))
    func launchEndsAtOnceWhenCompleteOrFailed() async {
        let complete: [Result<MenuBarScan, any Error>] = [.success(MenuBarFixture.named)]
        for replies in [complete, []] {
            let scanner = FakeScanner(replies)
            let model = MenuBarModel.fake(scanner: scanner)
            var endedAfterScans: [Int] = []
            model.onLaunchScanEnded = { endedAfterScans.append(scanner.scans.count) }
            model.note(.launch)
            #expect(await wait { endedAfterScans.count == 1 })
            try? await Task.sleep(for: .milliseconds(100))
            #expect(endedAfterScans == [1])
        }
    }

    @Test(
        "a scan that begins with every zone shown and ends with one collapsed, or the other way round, holds",
        .tags(.negative))
    func zonesChangedDuringScan() async {
        for (atStart, atEnd) in [(true, false), (false, true)] {
            var calls = 0
            let model = MenuBarModel.fake(zonesShown: {
                calls += 1
                return calls == 1 ? atStart : atEnd
            })
            let scans = record(model)
            model.readAgain()
            #expect(await wait { !scans.decisions.isEmpty })
            guard case .hold(let reasons) = scans.decisions.first else {
                Issue.record("a decision recorded while a zone changed during the scan (\(atStart), \(atEnd))")
                continue
            }
            #expect(reasons.contains(.zonesCollapsed))
        }
    }

    @Test("a layout marked unsettled after an unclean session holds every decision with recording paused")
    func recordingPaused() async {
        let model = MenuBarModel.fake(recordingPaused: true)
        let scans = record(model)
        model.readAgain()
        #expect(await wait { !scans.decisions.isEmpty })
        guard case .hold(let reasons) = scans.decisions.first else {
            Issue.record("a decision recorded while recording was paused")
            return
        }
        #expect(reasons.contains(.recordingPaused))
    }

    @Test("an item of an app that lists several shows its own name")
    func namedRows() async {
        let model = MenuBarModel.fake(scanner: FakeScanner([.success(MenuBarFixture.named)]))
        model.readAgain()
        #expect(await wait { model.reading != nil })
        #expect(model.rows.map(\.itemName) == [nil, nil, nil, nil, "CPU", "Memory", nil])
        #expect(
            model.rows.map(\.kind) == [
                .nookBar(.alwaysHiddenDivider), .nookBar(.hiddenDivider), .nookBar(.icon), .named, .named, .named,
                .system,
            ])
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

    // MARK: Slice 5

    @Test("a reading taken while NookBar arranges holds with arranging (R4.d)", .tags(.negative))
    func arrangingHolds() async {
        let time = FakeTime()
        var arranging = true
        let model = MenuBarModel(
            scanner: FakeScanner([.success(MenuBarFixture.named)]), apps: FakeRunningApps(),
            windows: FakeMenuBarWindows(), permissions: .fake(), now: { time.now() }, date: { Date() },
            sleep: { try await time.sleep($0) }, isArranging: { arranging })
        model.note(.readAgain)
        let end = Date().addingTimeInterval(2)
        while model.decision == nil, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        guard case .hold(let reasons) = model.decision else {
            Issue.record("expected a hold, got \(String(describing: model.decision))")
            return
        }
        #expect(reasons.contains(.arranging))
        arranging = false
    }

    @Test("a run's last reading becomes the reading the list shows, logged as arranged, outside the schedule")
    func arrangedReading() {
        let model = MenuBarModel.fake()
        var triggers: [ScanTrigger] = []
        model.onScan = { trigger, _, _, _ in triggers.append(trigger) }
        let reading = MenuBarReading(scan: MenuBarFixture.named, readAt: .now, readDate: Date())
        model.take(arranged: reading)
        #expect(model.reading == reading)
        #expect(model.lastComplete == reading)
        #expect(model.scannerState == .answered)
        #expect(model.decision != nil)
        #expect(triggers == [.arranged])
    }

    @Test("every zone shown at the user's request scans once (R10.a)")
    func zonesShownScans() async {
        let scanner = FakeScanner([.success(MenuBarFixture.named)])
        let model = MenuBarModel.fake(scanner: scanner)
        var triggers: [ScanTrigger] = []
        model.onScan = { trigger, _, _, _ in triggers.append(trigger) }
        model.note(.zonesShown)
        let end = Date().addingTimeInterval(2)
        while triggers.isEmpty, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(50))
        // A first reading finds a new set of items, so the settle scan of slice 3 follows it; one zones-shown scan.
        #expect(triggers.first == .zonesShown)
        #expect(triggers.filter { $0 == .zonesShown }.count == 1)
    }

    @Test("userDrag triggers an immediate scan and one settled follow-up scan without looping")
    func userDragTriggersFollowUp() async {
        let time = FakeTime()
        let model = MenuBarModel.fake(time: time)
        let scans = record(model)
        model.note(.userDrag)
        #expect(await wait { scans.triggers == [.userDrag, .userDrag, .settle] })
        #expect(time.sleeps.contains(.milliseconds(350)))
    }

    @Test(
        "UserDragSync scans directly when zones are already shown and leases Always Hidden temporarily when collapsed")
    func userDragSyncLeaseAndCoalesce() async {
        let time = FakeTime()
        var shown = true
        var granted = true
        var activeLease: UUID?
        var begins = 0
        var ends = 0
        let held = HeldScanner(reply: MenuBarFixture.named)
        let model = MenuBarModel(
            scanner: held, apps: FakeRunningApps(), windows: FakeMenuBarWindows(), permissions: .fake(),
            now: { time.now() }, date: { Date(timeIntervalSince1970: 1_800_000_000) },
            sleep: { try await time.sleep($0) }, zonesShown: { shown })
        var recorded: [(trigger: ScanTrigger, zonesShown: Bool)] = []
        model.onScan = { trigger, reading, _, _ in
            recorded.append((trigger, reading.zonesShown))
        }

        let sync = UserDragSync(
            everyZoneShown: { shown },
            accessibilityGranted: { granted },
            beginLease: {
                begins += 1
                let id = UUID()
                activeLease = id
                shown = true
                return id
            },
            endLease: { id in
                ends += 1
                if activeLease == id {
                    activeLease = nil
                    shown = false
                }
            },
            scanWithFollowUp: { model.note(.userDrag) },
            scanSettledAndWait: { await model.scanUserDragAndWait() },
            now: { time.now() },
            sleep: { try await time.sleep($0) },
            leaseSettleWait: .milliseconds(350))

        // 1. All zones shown -> scans directly with zero lease.
        sync.handleDrag()
        #expect(begins == 0)
        #expect(ends == 0)
        #expect(await wait { held.isHolding })
        held.release()
        #expect(await wait { !recorded.isEmpty })
        #expect(recorded.first?.trigger == .userDrag)
        #expect(recorded.first?.zonesShown == true)

        // 2. Without Accessibility when collapsed -> never flashes Always Hidden via lease.
        shown = false
        granted = false
        sync.handleDrag()
        #expect(begins == 0)
        #expect(ends == 0)

        // 3. Collapsed + Accessibility granted, two rapid drags -> holds one lease cleanly until settled scan completes.
        model.stop()
        let settledTime = FakeTime()
        let settledModel = MenuBarModel.fake(
            scanner: FakeScanner([.success(MenuBarFixture.named)]), time: settledTime, zonesShown: { shown })
        var settledRecorded: [(trigger: ScanTrigger, zonesShown: Bool)] = []
        settledModel.onScan = { trigger, reading, _, _ in
            settledRecorded.append((trigger, reading.zonesShown))
        }
        let settledSync = UserDragSync(
            everyZoneShown: { shown },
            accessibilityGranted: { true },
            beginLease: {
                begins += 1
                let id = UUID()
                activeLease = id
                shown = true
                return id
            },
            endLease: { id in
                ends += 1
                if activeLease == id {
                    activeLease = nil
                    shown = false
                }
            },
            scanWithFollowUp: { settledModel.note(.userDrag) },
            scanSettledAndWait: { await settledModel.scanUserDragAndWait() },
            now: { settledTime.now() },
            sleep: { try await settledTime.sleep($0) },
            leaseSettleWait: .milliseconds(350))
        settledSync.handleDrag()
        settledSync.handleDrag()
        #expect(begins == 1)
        #expect(activeLease != nil)
        #expect(await wait { !settledRecorded.isEmpty })
        #expect(await wait { activeLease == nil })
        settledModel.stop()
        #expect(begins == 1)
        #expect(ends == 1)
        #expect(shown == false)
        #expect(settledRecorded.first?.trigger == .userDrag)
        #expect(settledRecorded.first?.zonesShown == true)
    }

    @Test("UserDragSync.stop cancels pending sync and releases an open lease at once", .tags(.negative))
    func userDragSyncStopReleasesLease() {
        let time = FakeTime()
        var shown = false
        var ends = 0
        let sync = UserDragSync(
            everyZoneShown: { shown },
            accessibilityGranted: { true },
            beginLease: {
                shown = true
                return UUID()
            },
            endLease: { _ in
                ends += 1
                shown = false
            },
            scanWithFollowUp: {},
            scanSettledAndWait: {},
            now: { time.now() },
            sleep: { try await time.sleep($0) })
        sync.handleDrag()
        #expect(shown == true)
        sync.stop()
        #expect(ends == 1)
        #expect(shown == false)
    }

}

/// The reading Settings › Menu Bar asks for when it has no full reading (R2 of SPEC-FURL-2026-11-19-001): the lease and
/// the scans, in the order they come, on a menu bar model with a fake scanner.
@Suite("Full reading for Settings › Menu Bar")
struct FullReadingRequestTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// A request on a menu bar model whose zones show only while the rig's lease is held, two looks after it began
    /// unless every zone shows already; `log` keeps the leases and the scans other than settle scans.
    final class Rig {
        let time = FakeTime()
        var full = false
        var canRead = true
        var alwaysShown = false
        var lease: UUID?
        var looksUnderLease = 0
        var log: [String] = []
        // Lazy, so that their closures can capture the rig with no implicitly unwrapped optional, which Xcode 26's
        // swift-format flags; init still makes both, the model first.
        lazy var model: MenuBarModel = {
            let model = MenuBarModel.fake(time: time, zonesShown: { [unowned self] in self.shown })
            model.onScan = { [unowned self] trigger, reading, _, _ in
                guard trigger != .settle else { return }
                self.log.append("scan \(trigger.rawValue) shown \(reading.zonesShown)")
            }
            return model
        }()
        lazy var request = FullReadingRequest(
            hasFullReading: { [unowned self] in self.full },
            canRead: { [unowned self] in self.canRead },
            everyZoneShown: { [unowned self] in
                if self.lease != nil {
                    self.looksUnderLease += 1
                }
                return self.shown
            },
            beginLease: { [unowned self] in
                let id = UUID()
                self.lease = id
                self.log.append("lease")
                return id
            },
            endLease: { [unowned self] id in
                self.log.append("end")
                if self.lease == id {
                    self.lease = nil
                }
            },
            readAndWait: { [unowned self] in await self.model.noteAndWait(.zonesShown) },
            sleep: { [time] in try await time.sleep($0) })

        init() {
            _ = model
            _ = request
        }

        var shown: Bool {
            alwaysShown || (lease != nil && looksUnderLease > 2)
        }
    }

    @Test("with no full reading and the zones collapsed, a lease shows them for one zones-shown scan, then ends (R2.d)")
    func readsUnderALease() async {
        let rig = Rig()
        rig.request.request()
        #expect(await wait { rig.log.count == 3 })
        #expect(rig.log == ["lease", "scan zones-shown shown true", "end"])
        #expect(rig.lease == nil)
        rig.model.stop()
    }

    @Test("with every zone shown already, the request scans at once and takes no lease (R2.e)")
    func readsWithoutALease() async {
        let rig = Rig()
        rig.alwaysShown = true
        rig.request.request()
        #expect(await wait { !rig.log.isEmpty })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.log == ["scan zones-shown shown true"])
        rig.model.stop()
    }

    @Test("a full reading, or no way to read the bar, asks for nothing (R2.f)", .tags(.negative))
    func asksForNothing() async {
        let full = Rig()
        full.full = true
        full.request.request()
        let unreadable = Rig()
        unreadable.canRead = false
        unreadable.request.request()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(full.log.isEmpty)
        #expect(unreadable.log.isEmpty)
        full.model.stop()
        unreadable.model.stop()
    }

    @Test("stop ends the lease at once, and a request while one runs takes no second lease (R2.g)", .tags(.negative))
    func stopsAndTakesOneLease() async {
        let rig = Rig()
        rig.request.request()
        rig.request.request()
        #expect(rig.log == ["lease"])
        rig.request.stop()
        #expect(rig.log == ["lease", "end"])
        #expect(rig.lease == nil)
        rig.request.request()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(rig.log == ["lease", "end"])
        rig.model.stop()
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
