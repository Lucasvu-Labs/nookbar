import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// HIDE-08 (R2, R7 of SPEC-FURL-2026-11-10-001, R4 and R10 of SPEC-FURL-2026-11-20-003): Visible items that leave the
/// icon no room right of a notch move first into Hidden through the arrangement's queue, once a session, and an item
/// whose run did not reach its target in at most three runs, on a fake bar that NookBar's drags rearrange as macOS
/// would. No test posts an event.
@Suite("Notch run")
struct NotchRunTests {
    private func key(_ name: String) -> ItemKey {
        FakeArrangeBar.key(name)
    }

    /// A main display 2000 pt wide whose notch spans x 1760 to 1780, so that 172 pt are left right of it once
    /// `NotchCheck.clearance` (48 pt) is kept free (R4 of SPEC-FURL-2026-11-20-003). The standard bar's icon, `a` and `b`,
    /// from x 1814 to the right edge, take 186 pt, so `a` must go; the icon and `b` alone take 162.
    static let notched = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2000, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2000, height: 1410), safeAreaTop: 30,
        auxiliaryTopLeftArea: ScreenRect(x: 0, y: 1410, width: 1760, height: 30),
        auxiliaryTopRightArea: ScreenRect(x: 1780, y: 1410, width: 220, height: 30))

    private func settings(moveFromNotch: Bool = true, unsettled: Bool = false, mode: ProfileMode? = nil)
        -> NookBarSettings
    {
        var settings = NookBarSettings.defaults
        settings.menuBar.moveFromNotch = moveFromNotch
        settings.layoutUnsettled = unsettled
        settings.profiles.mode = mode
        return settings
    }

    private func lines(_ rig: LayoutRig) -> [String] {
        rig.events.map(\.logLine).filter { $0.hasPrefix("Notch check") }
    }

    @Test(
        "R2.a, R4: with the setting on, a Visible item that does not fit right of the notch moves first into Hidden, and is saved"
    )
    func movesUnderTheNotch() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .notch, result: .done(drags: 1)))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.bar.slots[3] == .item("a"))
        #expect(rig.saved?.hidden == [key("a"), key("h")])
        #expect(rig.saved?.visible == [key("b")])
        #expect(lines(rig).first == "Notch check: 1 of 2 visible items do not fit right of a notch")
    }

    @Test("R2, R4: a later reading that finds another Visible item that does not fit moves it too")
    func theNextItemFollows() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        // h's app quits, so the icon and b shift left: they take 186 pt again, so b must go now.
        rig.bar.slots.removeAll { $0 == .item("h") }
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.dragger.drags.count == 2 })
        #expect(rig.saved?.visible == [])
        #expect(Set(rig.saved?.hidden ?? []) == [key("a"), key("b"), key("h")])
    }

    @Test("R2.f: with the setting off, nothing moves and nothing is logged", .tags(.negative))
    func settingOff() async {
        let rig = LayoutRig(settings: settings(moveFromNotch: false), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        await rig.settle()
        #expect(rig.dragger.drags.isEmpty)
        #expect(lines(rig).isEmpty)
    }

    @Test("R2.d: without a display that has a notch, nothing moves and nothing is logged", .tags(.negative))
    func noNotch() async {
        let rig = LayoutRig(settings: settings())
        rig.note(.hold([.unsettled]))
        await rig.settle()
        #expect(rig.dragger.drags.isEmpty)
        #expect(lines(rig).isEmpty)
    }

    @Test(
        "R10.a of SPEC-FURL-2026-11-20-003: an item whose run did not reach its target is tried again at the next reading"
    )
    func failedRunIsTriedAgain() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.bar.ignoresDrags = true
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        let drags = rig.dragger.drags.count
        #expect(drags > 0)
        #expect(rig.saved == LayoutRig.standardLayout)
        rig.bar.ignoresDrags = false
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.dragger.drags.count > drags })
        #expect(await rig.settle { rig.saved?.hidden == [key("a"), key("h")] })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .notch, result: .done(drags: 1)))
    }

    @Test(
        "R2.g, R10.b of SPEC-FURL-2026-11-20-003: an item whose runs never reach their target is tried in three runs a session, then not again",
        .tags(.negative))
    func atMostThreeRunsASession() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.bar.ignoresDrags = true
        var counts: [Int] = []
        for reading in 1...5 {
            let before = rig.dragger.drags.count
            rig.note(.hold([.unsettled]))
            if reading <= 3 {
                #expect(await rig.settle { rig.dragger.drags.count > before })
            } else {
                try? await Task.sleep(for: .milliseconds(50))
                await rig.settle()
            }
            counts.append(rig.dragger.drags.count)
        }
        #expect(counts[0] > 0 && counts[1] > counts[0] && counts[2] > counts[1])
        #expect(counts[3] == counts[2] && counts[4] == counts[2])
        #expect(rig.saved == LayoutRig.standardLayout)
    }

    @Test(
        "R10 of SPEC-FURL-2026-11-20-003 (review F8): Stop during a notch run ends the tries of its items for the session",
        .tags(.negative))
    func stopEndsTheTries() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.bar.ignoresDrags = true
        rig.dragger.holdsDrag = 1
        rig.note(.hold([.unsettled]))
        let end = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.dragger.drags.count == 1)
        rig.controller.cancel()
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.kind == .notch)
        let drags = rig.dragger.drags.count
        rig.note(.hold([.unsettled]))
        try? await Task.sleep(for: .milliseconds(50))
        await rig.settle()
        #expect(rig.dragger.drags.count == drags)
    }

    @Test("R2.h: without Accessibility nothing is posted, and the reason is logged once", .tags(.negative))
    func noAccessibility() async {
        let rig = LayoutRig(settings: settings(), accessibility: false, displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        rig.note(.hold([.unsettled]))
        await rig.settle()
        #expect(rig.dragger.drags.isEmpty)
        #expect(
            lines(rig) == [
                "Notch check: 1 of 2 visible items do not fit right of a notch",
                "Notch check: not moving 1 items: no-accessibility",
            ])
    }

    @Test(
        "a copy that records drags, a locked profile, a mode or an unsettled layout moves nothing and says why",
        .tags(.negative))
    func holds() async {
        let recording = LayoutRig(settings: settings(), displays: [Self.notched], recordsDrags: true)
        recording.note(.hold([.unsettled]))
        #expect(lines(recording).last == "Notch check: not moving 1 items: recording")
        let locked = LayoutRig(
            profiles: ProfileSet.recording(LayoutRig.standardLayout, into: nil, newID: LayoutRig.everydayID)
                .updatingActive { $0.locked = true },
            settings: settings(), displays: [Self.notched])
        locked.note(.hold([.unsettled]))
        #expect(lines(locked).last == "Notch check: not moving 1 items: locked")
        let mode = LayoutRig(settings: settings(mode: .focusMode), displays: [Self.notched])
        mode.note(.hold([.unsettled]))
        #expect(lines(mode).last == "Notch check: not moving 1 items: mode-on")
        let unsettled = LayoutRig(settings: settings(unsettled: true), displays: [Self.notched])
        unsettled.note(.hold([.recordingPaused]))
        #expect(lines(unsettled).last == "Notch check: not moving 1 items: unsettled")
        for rig in [recording, locked, mode, unsettled] {
            await rig.settle()
            #expect(rig.dragger.drags.isEmpty)
        }
    }

    @Test("R2.i: a reading without NookBar's icon moves nothing and says so once", .tags(.negative))
    func noIcon() async {
        let bar = FakeArrangeBar([
            .item("x"), .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"), .own(.hiddenDivider),
            .own(.hiddenExtension), .item("a"), .item("b"),
        ])
        let rig = LayoutRig(bar: bar, settings: settings(), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        rig.note(.hold([.unsettled]))
        await rig.settle()
        #expect(rig.dragger.drags.isEmpty)
        #expect(lines(rig) == ["Notch check: no icon in the reading"])
    }
}
