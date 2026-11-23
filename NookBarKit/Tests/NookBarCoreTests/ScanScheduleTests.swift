import Foundation
import NookBarCore
import Testing

/// When NookBar reads the menu bar (R4, R6): events only, a settle scan after them, one retry, a pause after three
/// failures.
@Suite("Scan schedule")
struct ScanScheduleTests {
    private let t = ContinuousClock.now

    private func at(milliseconds: Int) -> ContinuousClock.Instant {
        t.advanced(by: .milliseconds(milliseconds))
    }

    private func at(seconds: Double) -> ContinuousClock.Instant {
        t.advanced(by: .milliseconds(Int(seconds * 1000)))
    }

    /// A reading taken at `instant`: NookBar's dividers and icon, and one app with one item per title.
    private func reading(
        at instant: ContinuousClock.Instant, titles: [String] = ["A"], trusted: Bool = true,
        outcome: ScanOutcome = .read, zonesShown: Bool = true
    ) -> ScanSchedule.Result {
        let nookBar = ScanTarget(processIdentifier: 3, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar")
        let target = ScanTarget(processIdentifier: 7, bundleIdentifier: "com.example.stats", name: "Stats")
        let own = [(ControlItem.alwaysHiddenDivider, 940.0), (.hiddenDivider, 970), (.icon, 1000)].map {
            control, x in
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.lucasvu-labs.nookbar", identifier: control.identifier,
                    frame: ScreenRect(x: x, y: 0, width: 24, height: 24)),
                appName: "NookBar")
        }
        let items = titles.enumerated().map { index, title in
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: "com.example.stats", title: title,
                    frame: ScreenRect(x: Double(index) * 30, y: 0, width: 24, height: 24)),
                appName: "Stats")
        }
        let scan = MenuBarScan(
            trusted: trusted,
            apps: [AppScan(target: nookBar, outcome: .read), AppScan(target: target, outcome: outcome)],
            items: own + items)
        return .reply(MenuBarReading(scan: scan, readAt: instant, readDate: Date(), zonesShown: zonesShown))
    }

    @Test("the constants: 500 ms window, settle 25 s later, two settle scans in a row, a pause after three failures")
    func constants() {
        #expect(ScanSchedule.appsWindow == .milliseconds(500))
        #expect(ScanSchedule.settleDelay == .seconds(25))
        #expect(ScanSchedule.settleScansInARow == 2)
        #expect(ScanSchedule.failuresBeforePause == 3)
    }

    @Test("ten apps quitting within 300 ms make one scan, 500 ms after the first", .tags(.negative))
    func appsWindow() {
        var schedule = ScanSchedule()
        for index in 0..<10 {
            #expect(schedule.note(.appsChanged(launched: false), at: at(milliseconds: index * 30)) == nil)
        }
        #expect(schedule.nextWake == at(milliseconds: 500))
        #expect(schedule.due(at: at(milliseconds: 499)) == nil)
        #expect(schedule.due(at: at(milliseconds: 500)) == .appsQuit)
        #expect(schedule.due(at: at(milliseconds: 501)) == nil)
        #expect(schedule.isScanning)
    }

    @Test("a window in which an app opened and another quit counts as an app opening")
    func launchAndQuit() {
        var schedule = ScanSchedule()
        _ = schedule.note(.appsChanged(launched: false), at: at(milliseconds: 0))
        _ = schedule.note(.appsChanged(launched: true), at: at(milliseconds: 100))
        #expect(schedule.due(at: at(milliseconds: 500)) == .appsLaunched)
    }

    @Test("launch scans at once; its reading counts as a change, and the settle scan 25 s later records")
    func launchThenSettle() {
        var schedule = ScanSchedule()
        #expect(schedule.note(.launch, at: t) == .launch)
        #expect(schedule.finished(reading(at: t), at: t) == ScanSchedule.Finish(next: nil, beganPause: false))
        #expect(schedule.itemSetChangedAt == t)
        #expect(schedule.nextWake == at(seconds: 25))
        #expect(schedule.due(at: at(seconds: 24.9)) == nil)
        #expect(schedule.due(at: at(seconds: 25)) == .settle)
        let settled = reading(at: at(seconds: 25.04))
        #expect(schedule.finished(settled, at: at(seconds: 25.04)).next == nil)
        #expect(schedule.nextWake == nil)
        #expect(schedule.itemSetChangedAt == t)
        guard case .reply(let settledReading) = settled else { return }
        #expect(settledReading.decision(itemSetChangedAt: t, mainMenuBarOnScreen: true) == .record)
    }

    @Test("an item whose title changes at every read makes at most two settle scans", .tags(.negative))
    func boundedSettleScans() {
        var schedule = ScanSchedule()
        _ = schedule.note(.appsChanged(launched: true), at: t)
        #expect(schedule.due(at: at(milliseconds: 500)) == .appsLaunched)
        _ = schedule.finished(reading(at: at(seconds: 1), titles: ["1 %", "CPU"]), at: at(seconds: 1))
        var settleScans = 0
        var title = 2
        while let wake = schedule.nextWake, settleScans < 10 {
            #expect(schedule.due(at: wake) == .settle)
            settleScans += 1
            _ = schedule.finished(reading(at: wake, titles: ["\(title) %", "CPU"]), at: wake)
            title += 1
        }
        #expect(settleScans == 2)
        #expect(schedule.nextWake == nil)
    }

    @Test("no settle scan while NookBarScanner is not trusted", .tags(.negative))
    func noSettleWhenNotTrusted() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t, titles: [], trusted: false, outcome: .notTrusted), at: t)
        #expect(schedule.nextWake == nil)
    }

    @Test("Read Again settles only when it finds a different set of items")
    func readAgainSettlesOnChange() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.due(at: at(seconds: 25)) == .settle)
        _ = schedule.finished(reading(at: at(seconds: 25)), at: at(seconds: 25))
        #expect(schedule.note(.readAgain, at: at(seconds: 60)) == .readAgain)
        _ = schedule.finished(reading(at: at(seconds: 60)), at: at(seconds: 60))
        #expect(schedule.nextWake == nil)
        #expect(schedule.note(.readAgain, at: at(seconds: 70)) == .readAgain)
        _ = schedule.finished(reading(at: at(seconds: 70), titles: ["A", "B"]), at: at(seconds: 70))
        #expect(schedule.itemSetChangedAt == at(seconds: 70))
        #expect(schedule.nextWake == at(seconds: 95))
    }

    @Test("a scan asked for while one runs waits, and the waiting ones run once after it")
    func oneScanAtATime() {
        var schedule = ScanSchedule()
        #expect(schedule.note(.launch, at: t) == .launch)
        #expect(schedule.note(.readAgain, at: at(milliseconds: 10)) == nil)
        #expect(schedule.note(.displaysChanged, at: at(milliseconds: 20)) == nil)
        #expect(schedule.finished(reading(at: at(milliseconds: 50)), at: at(milliseconds: 50)).next == .readAgain)
        #expect(schedule.isScanning)
        #expect(schedule.finished(reading(at: at(milliseconds: 90)), at: at(milliseconds: 90)).next == nil)
        #expect(!schedule.isScanning)
    }

    @Test(
        "a settle scan that comes due while an app scan runs gives way to the settle scan 25 s after that app scan",
        .tags(.negative))
    func settleQueuedBehindEvent() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        _ = schedule.note(.appsChanged(launched: true), at: at(seconds: 24))
        #expect(schedule.due(at: at(seconds: 24.5)) == .appsLaunched)
        #expect(schedule.due(at: at(seconds: 25)) == nil)
        #expect(
            schedule.finished(reading(at: at(seconds: 25.1)), at: at(seconds: 25.1))
                == ScanSchedule.Finish(next: nil, beganPause: false))
        #expect(schedule.nextWake == at(seconds: 50.1))
    }

    @Test("a settle scan waiting behind a scan that finds NookBarScanner not trusted does not run", .tags(.negative))
    func settleQueuedBehindUntrusted() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.note(.readAgain, at: at(seconds: 24.9)) == .readAgain)
        #expect(schedule.due(at: at(seconds: 25)) == nil)
        let untrusted = reading(at: at(seconds: 25.1), titles: [], trusted: false, outcome: .notTrusted)
        #expect(
            schedule.finished(untrusted, at: at(seconds: 25.1)) == ScanSchedule.Finish(next: nil, beganPause: false))
        #expect(schedule.nextWake == nil)
    }

    @Test("a scan without a reply is retried once, and the retry is not retried")
    func retriesOnce() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        #expect(schedule.finished(.noReply, at: at(seconds: 1)).next == .retry)
        #expect(schedule.finished(.noReply, at: at(seconds: 2)).next == nil)
        #expect(schedule.failureStreak == 2)
        #expect(!schedule.isPaused)
    }

    @Test("a reply cut short by the deadline, or with an app timed out, is retried once; the retry is not")
    func retriesCutShortReplies() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        #expect(schedule.finished(reading(at: t, outcome: .notReached), at: t).next == .retry)
        #expect(schedule.finished(reading(at: at(seconds: 1), outcome: .notReached), at: at(seconds: 1)).next == nil)
        #expect(schedule.note(.readAgain, at: at(seconds: 2)) == .readAgain)
        #expect(schedule.finished(reading(at: at(seconds: 2), outcome: .timedOut), at: at(seconds: 2)).next == .retry)
    }

    @Test("R2.a of SPEC-FURL-2026-11-22-005: a launch reply whose only gap is an app timed out is retried at once")
    func retriesALaunchWithAnAppTimedOut() {
        var schedule = ScanSchedule()
        #expect(schedule.note(.launch, at: t) == .launch)
        #expect(
            schedule.finished(reading(at: t, outcome: .timedOut), at: t)
                == ScanSchedule.Finish(next: .retry, beganPause: false))
        #expect(schedule.isScanning)
    }

    @Test("R2.b of SPEC-FURL-2026-11-22-005: a retry with an app still timed out is not retried", .tags(.negative))
    func doesNotRetryARetryWithAnAppTimedOut() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        #expect(schedule.finished(reading(at: t, outcome: .timedOut), at: t).next == .retry)
        let later = at(milliseconds: 200)
        #expect(schedule.finished(reading(at: later, outcome: .timedOut), at: later).next == nil)
        #expect(!schedule.isScanning)
    }

    @Test(
        "R2.c of SPEC-FURL-2026-11-22-005: a reply with an app that failed or refused is not retried", .tags(.negative))
    func doesNotRetryAFailedApp() {
        for outcome in [ScanOutcome.failed, .refused] {
            var schedule = ScanSchedule()
            _ = schedule.note(.launch, at: t)
            #expect(schedule.finished(reading(at: t, outcome: outcome), at: t).next == nil)
        }
    }

    @Test("after three failures in a row NookBar stops scanning on its own until an app opens", .tags(.negative))
    func pausesAfterThreeFailures() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        #expect(schedule.finished(.noReply, at: at(seconds: 1)) == ScanSchedule.Finish(next: .retry, beganPause: false))
        #expect(schedule.finished(.noReply, at: at(seconds: 2)) == ScanSchedule.Finish(next: nil, beganPause: false))
        #expect(schedule.note(.appsChanged(launched: false), at: at(seconds: 3)) == nil)
        #expect(schedule.due(at: at(seconds: 3.5)) == .appsQuit)
        #expect(schedule.finished(.noReply, at: at(seconds: 4)) == ScanSchedule.Finish(next: nil, beganPause: true))
        #expect(schedule.isPaused)
        #expect(schedule.note(.appsChanged(launched: false), at: at(seconds: 5)) == nil)
        #expect(schedule.due(at: at(seconds: 6)) == nil)
        #expect(schedule.note(.accessibilityGranted, at: at(seconds: 7)) == nil)
        #expect(schedule.note(.appsChanged(launched: true), at: at(seconds: 8)) == nil)
        #expect(!schedule.isPaused)
        #expect(schedule.due(at: at(seconds: 8.5)) == .appsLaunched)
    }

    @Test("Read Again and a display change end a pause at once")
    func readAgainEndsPause() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(.noReply, at: t)
        _ = schedule.finished(.noReply, at: t)
        _ = schedule.note(.readAgain, at: t)
        #expect(schedule.finished(.noReply, at: t).beganPause)
        #expect(schedule.note(.readAgain, at: at(seconds: 1)) == .readAgain)
        #expect(!schedule.isPaused)
        #expect(schedule.failureStreak == 3)
        _ = schedule.finished(reading(at: at(seconds: 1)), at: at(seconds: 1))
        #expect(schedule.failureStreak == 0)
        #expect(schedule.note(.displaysChanged, at: at(seconds: 2)) == .displaysChanged)
    }

    @Test(
        "Read Again asked for behind a waiting app scan runs after the scan in flight, even when that scan begins a pause",
        .tags(.negative))
    func readAgainOutlivesPause() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(.noReply, at: t)
        _ = schedule.finished(.noReply, at: t)
        #expect(schedule.note(.displaysChanged, at: at(seconds: 1)) == .displaysChanged)
        #expect(schedule.note(.appsChanged(launched: false), at: at(seconds: 1)) == nil)
        #expect(schedule.due(at: at(seconds: 1.5)) == nil)
        #expect(schedule.note(.readAgain, at: at(seconds: 1.6)) == nil)
        #expect(
            schedule.finished(.noReply, at: at(seconds: 2)) == ScanSchedule.Finish(next: .readAgain, beganPause: false))
        #expect(!schedule.isPaused)
    }

    @Test("after one failure the next event scans again", .tags(.negative))
    func oneFailureDoesNotStop() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(.noReply, at: t)
        _ = schedule.finished(reading(at: at(seconds: 1)), at: at(seconds: 1))
        _ = schedule.note(.appsChanged(launched: false), at: at(seconds: 2))
        #expect(schedule.due(at: at(seconds: 2.5)) == .appsQuit)
    }

    @Test("the set of items changes at the first reading and at each reading whose set differs")
    func itemSetChanges() {
        var schedule = ScanSchedule()
        #expect(schedule.itemSetChangedAt == nil)
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.itemSetChangedAt == t)
        _ = schedule.note(.readAgain, at: at(seconds: 40))
        _ = schedule.finished(reading(at: at(seconds: 40)), at: at(seconds: 40))
        #expect(schedule.itemSetChangedAt == t)
        _ = schedule.note(.displaysChanged, at: at(seconds: 50))
        _ = schedule.finished(reading(at: at(seconds: 50), titles: ["A", "B"]), at: at(seconds: 50))
        #expect(schedule.itemSetChangedAt == at(seconds: 50))
    }

    @Test("a reading taken while a zone was collapsed does not count as the set changing (R3.c)", .tags(.negative))
    func collapsedReadingKeepsTheClock() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t, titles: ["A", "B"]), at: t)
        #expect(schedule.itemSetChangedAt == t)
        _ = schedule.note(.readAgain, at: at(seconds: 10))
        _ = schedule.finished(reading(at: at(seconds: 10), titles: ["B"], zonesShown: false), at: at(seconds: 10))
        #expect(schedule.itemSetChangedAt == t)
        _ = schedule.note(.readAgain, at: at(seconds: 30))
        _ = schedule.finished(reading(at: at(seconds: 30), titles: ["A", "B"]), at: at(seconds: 30))
        #expect(schedule.itemSetChangedAt == t)
        _ = schedule.note(.readAgain, at: at(seconds: 40))
        _ = schedule.finished(reading(at: at(seconds: 40), titles: ["A"]), at: at(seconds: 40))
        #expect(schedule.itemSetChangedAt == at(seconds: 40))
    }

    @Test("every zone shown at the user's request scans once, and with the same set no settle scan follows (R10)")
    func zonesShownScan() {
        #expect(ScanTrigger.zonesShown.rawValue == "zones-shown")
        #expect(ScanTrigger.arranged.rawValue == "arranged")
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.due(at: at(seconds: 25)) == .settle)
        _ = schedule.finished(reading(at: at(seconds: 25)), at: at(seconds: 25))
        #expect(schedule.nextWake == nil)
        #expect(schedule.note(.zonesShown, at: at(seconds: 60)) == .zonesShown)
        let finish = schedule.finished(reading(at: at(seconds: 60)), at: at(seconds: 60))
        #expect(finish.next == nil)
        #expect(schedule.nextWake == nil)
    }

    @Test(
        "a Space change while a notch move waits to be tried again scans once, and with the same set no settle scan follows (R3 of SPEC-FURL-2026-11-21-006)"
    )
    func spaceChangedScan() {
        #expect(ScanTrigger.spaceChanged.rawValue == "space-changed")
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.due(at: at(seconds: 25)) == .settle)
        _ = schedule.finished(reading(at: at(seconds: 25)), at: at(seconds: 25))
        #expect(schedule.note(.spaceChanged, at: at(seconds: 60)) == .spaceChanged)
        let finish = schedule.finished(reading(at: at(seconds: 60)), at: at(seconds: 60))
        #expect(finish.next == nil)
        #expect(schedule.nextWake == nil)
    }

    @Test(
        "a Space change starts no scan while scanning is paused, and does not end the pause (R3 of SPEC-FURL-2026-11-21-006)",
        .tags(.negative))
    func spaceChangedWhilePaused() {
        var schedule = ScanSchedule()
        _ = schedule.note(.launch, at: t)
        _ = schedule.finished(.noReply, at: at(seconds: 1))
        _ = schedule.finished(.noReply, at: at(seconds: 2))
        _ = schedule.note(.appsChanged(launched: false), at: at(seconds: 3))
        _ = schedule.due(at: at(seconds: 3.5))
        #expect(schedule.finished(.noReply, at: at(seconds: 4)).beganPause)
        #expect(schedule.note(.spaceChanged, at: at(seconds: 5)) == nil)
        #expect(schedule.isPaused)
    }

    @Test("userDrag triggers an immediate scan unless paused (SPEC-5 R5)")
    func userDragScans() {
        #expect(ScanTrigger.userDrag.rawValue == "user-drag")
        var schedule = ScanSchedule()
        #expect(schedule.note(.userDrag, at: t) == .userDrag)
        _ = schedule.finished(reading(at: t), at: t)

        // While paused, userDrag does not fire until pause clears.
        _ = schedule.note(.appsChanged(launched: false), at: at(seconds: 1))
        _ = schedule.due(at: at(seconds: 1.5))
        _ = schedule.finished(.noReply, at: at(seconds: 2))
        _ = schedule.note(.appsChanged(launched: false), at: at(seconds: 3))
        _ = schedule.due(at: at(seconds: 3.5))
        _ = schedule.finished(.noReply, at: at(seconds: 4))
        _ = schedule.note(.appsChanged(launched: false), at: at(seconds: 5))
        _ = schedule.due(at: at(seconds: 5.5))
        _ = schedule.finished(.noReply, at: at(seconds: 6))
        #expect(schedule.isPaused)
        #expect(schedule.note(.userDrag, at: at(seconds: 7)) == nil)
    }

    @Test("userDrag schedules one 350 ms settle follow-up scan without looping; userDragSettled skips follow-up")
    func userDragFollowUpAndSettled() {
        var schedule = ScanSchedule()
        #expect(schedule.note(.userDrag, at: t) == .userDrag)
        _ = schedule.finished(reading(at: t), at: t)
        #expect(schedule.nextWake == at(milliseconds: 350))
        #expect(schedule.due(at: at(milliseconds: 349)) == nil)
        #expect(schedule.due(at: at(milliseconds: 350)) == .userDrag)
        _ = schedule.finished(reading(at: at(milliseconds: 350)), at: at(milliseconds: 350))
        // Follow-up does not schedule another 350 ms scan; only 25 s settle remains.
        #expect(schedule.nextWake == at(seconds: 25.35))

        // userDragSettled emits one immediate .userDrag and schedules no extra 350 ms follow-up.
        var settledSchedule = ScanSchedule()
        #expect(settledSchedule.note(.userDragSettled, at: t) == .userDrag)
        _ = settledSchedule.finished(reading(at: t), at: t)
        #expect(settledSchedule.nextWake == at(seconds: 25))
    }
}
