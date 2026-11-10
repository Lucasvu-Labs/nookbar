import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// HIDE-08 (R2, R7 of SPEC-FURL-2026-11-10-001): Visible items under a notch move first into Hidden through the
/// arrangement's queue, once a session, on a fake bar that NookBar's drags rearrange as macOS would. No test posts an
/// event.
@Suite("Notch run")
struct NotchRunTests {
    private func key(_ name: String) -> ItemKey {
        FakeArrangeBar.key(name)
    }

    /// A main display 2000 pt wide whose notch spans x 1830 to 1850: the standard bar's `a`, at x 1838 to 1862, is under
    /// it, `b`, at x 1862 to 1886, is not.
    static let notched = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2000, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2000, height: 1410), safeAreaTop: 30,
        auxiliaryTopLeftArea: ScreenRect(x: 0, y: 1410, width: 1830, height: 30),
        auxiliaryTopRightArea: ScreenRect(x: 1850, y: 1410, width: 150, height: 30))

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

    @Test("R2.a: with the setting on, a Visible item under the notch moves first into Hidden in one run, and is saved")
    func movesUnderTheNotch() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .notch, result: .done(drags: 1)))
        #expect(rig.dragger.drags.count == 1)
        #expect(rig.bar.slots[3] == .item("a"))
        #expect(rig.saved?.hidden == [key("a"), key("h")])
        #expect(rig.saved?.visible == [key("b")])
        #expect(lines(rig).first == "Notch check: 1 of 2 visible items under a notch")
    }

    @Test("R2: a later reading that finds another Visible item under the notch moves it too")
    func theNextItemFollows() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        // h's app quits, so the icon and b shift: b, at x 1838 to 1862, is under the notch now.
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
        "R2.g: an item tried once this session is not tried again, though it is still under the notch", .tags(.negative)
    )
    func onceASession() async {
        let rig = LayoutRig(settings: settings(), displays: [Self.notched])
        rig.bar.ignoresDrags = true
        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        let drags = rig.dragger.drags.count
        #expect(drags > 0)
        rig.note(.hold([.unsettled]))
        await rig.settle()
        #expect(rig.dragger.drags.count == drags)
        #expect(rig.saved == LayoutRig.standardLayout)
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
                "Notch check: 1 of 2 visible items under a notch", "Notch check: not moving 1 items: no-accessibility",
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
