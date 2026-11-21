import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Slice 8's runs of `LayoutController` on the fake bar (R1, R2, R5, R6, R7, R10 of SPEC-FURL-2026-11-09-010): switching
/// profiles, Stop, the lock, Focus Mode, Clean Setup and New Profile. No test posts an event or makes a status item.
enum ProfileSample {
    static func key(_ name: String) -> ItemKey {
        FakeArrangeBar.key(name)
    }

    static func id(_ last: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, last))
    }

    static let workID = id(7)
    static let homeID = id(8)
    static let awayID = id(9)

    /// Everyday, in use, with the standard bar's arrangement, and Work with `work`.
    static func set(
        work: Arrangement, workLocked: Bool = false, everydayLocked: Bool = false, focusAllowlist: [ItemKey] = [],
        more: [Profile] = []
    ) -> ProfileSet {
        let everyday = Profile(
            id: LayoutRig.everydayID, name: "Everyday", locked: everydayLocked, focusAllowlist: focusAllowlist,
            arrangement: LayoutRig.standardLayout)
        let workProfile = Profile(
            id: workID, name: "Work", symbol: "briefcase", locked: workLocked, arrangement: work)
        return ProfileSet(profiles: [everyday, workProfile] + more, activeProfile: LayoutRig.everydayID)
    }

    /// Work: a in Hidden.
    static let workLayout = Arrangement(visible: [key("b")], hidden: [key("a"), key("h")], alwaysHidden: [key("x")])

    /// Every item in Always Hidden: three moves from the standard bar.
    static let allAlwaysHidden = Arrangement(alwaysHidden: [key("a"), key("b"), key("h"), key("x")])
}

@Suite("Profile switches")
struct ProfileSwitchTests {
    private func key(_ name: String) -> ItemKey { ProfileSample.key(name) }

    @Test("a switch posts the fewest drags, makes Work the one in use and records its reading (R2)")
    func switchToWork() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        #expect(rig.controller.requestProfile(ProfileSample.workID, source: .settings) == .accepted)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .profile, result: .done(drags: 1)))
        #expect(rig.store.profiles?.activeProfile == ProfileSample.workID)
        #expect(rig.controller.requestedProfile == nil)
        #expect(rig.bar.slots[3] == .item("a"))
        #expect(rig.store.profiles?.active?.arrangement == ProfileSample.workLayout)
    }

    @Test("with 40 items and drags that take no time, the requested profile and the plan show within 100 ms (R2.b)")
    func logicalSwitchWithin100ms() async {
        let items = (0..<40).map { "i\($0)" }
        let bar = FakeArrangeBar(
            [
                .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider),
                .own(.hiddenExtension), .own(.icon),
            ] + items.map(FakeArrangeBar.Slot.item))
        let keys = items.map(key)
        let wide = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 4000, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 4000, height: 1410))
        let everyday = Profile(id: LayoutRig.everydayID, name: "Everyday", arrangement: Arrangement(visible: keys))
        let work = Profile(
            id: ProfileSample.workID, name: "Work",
            arrangement: Arrangement(visible: Array(keys.dropFirst(10)), hidden: Array(keys.prefix(10))))
        let rig = LayoutRig(
            bar: bar, profiles: ProfileSet(profiles: [everyday, work], activeProfile: everyday.id), displays: [wide])
        rig.note(.record)
        let start = ContinuousClock.now
        #expect(rig.controller.requestProfile(work.id, source: .shortcut) == .accepted)
        #expect(rig.controller.requestedProfile == work.id)
        var planned = false
        while !planned, start.duration(to: .now) < .seconds(2) {
            planned = rig.events.contains(.planned(.profile, moves: 10, pass: 1))
            if !planned {
                try? await Task.sleep(for: .milliseconds(1))
            }
        }
        #expect(planned)
        #expect(start.duration(to: .now) < .milliseconds(100))
        #expect(await rig.settle(seconds: 5) { rig.controller.lastArrangement != nil })
        #expect(rig.store.profiles?.activeProfile == work.id)
    }

    @Test("while the drags run the requested profile shows and the state reads running, until they end (R2.c)")
    func applyingUntilDone() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .menu)
        #expect(rig.controller.requestedProfile == ProfileSample.workID)
        var waited = 0
        while !rig.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
        #expect(rig.dragger.waiting)
        #expect(rig.controller.activity == .running(.profile, moved: 0, of: 1))
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.store.profiles?.activeProfile == ProfileSample.workID)
    }

    @Test("a profile ID that does not exist changes nothing and starts no run (R2.d)", .tags(.negative))
    func unknownProfile() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        #expect(rig.controller.requestProfile(ProfileSample.id(99), source: .shortcut) == .unknownProfile)
        #expect(await rig.settle())
        #expect(rig.controller.requestedProfile == nil)
        #expect(rig.controller.lastArrangement == nil)
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.events.contains(.requested(.shortcut, .unknownProfile)))
    }

    @Test(
        "a request while a run goes waits, a newer one replaces it, and two runs never overlap (R2.e)",
        .tags(.negative))
    func queuedRequests() async {
        let home = Profile(id: ProfileSample.homeID, name: "Home", arrangement: LayoutRig.standardLayout)
        let away = Profile(
            id: ProfileSample.awayID, name: "Away",
            arrangement: Arrangement(visible: [key("a")], hidden: [key("b"), key("h")], alwaysHidden: [key("x")]))
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, more: [home, away]))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        var waited = 0
        while !rig.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
        rig.controller.requestProfile(ProfileSample.homeID, source: .settings)
        #expect(rig.controller.requestedProfile == ProfileSample.homeID)
        rig.controller.requestProfile(ProfileSample.awayID, source: .settings)
        #expect(rig.controller.requestedProfile == ProfileSample.awayID)
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.store.profiles?.activeProfile == ProfileSample.awayID })
        let profileRuns = rig.events.filter { event in
            if case .finished(.profile, _) = event { true } else { false }
        }
        #expect(profileRuns.count == 2)
        let plans = rig.events.compactMap { event -> Int? in
            if case .planned(.profile, let moves, 1) = event { moves } else { nil }
        }
        #expect(plans == [1, 2])
    }

    @Test(
        "a drag that does not land stops the switch: the old profile stays in use, nothing is saved, and the layout is unsettled (R2.f)",
        .tags(.negative))
    func failedSwitch() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.allAlwaysHidden))
        rig.note(.record)
        let saves = rig.store.saves
        rig.bar.acceptedDrags = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        #expect(await rig.settle(seconds: 8) { rig.controller.lastArrangement != nil })
        guard case .failed(.notReached, _) = rig.controller.lastArrangement?.result else {
            Issue.record("expected notReached, got \(String(describing: rig.controller.lastArrangement))")
            return
        }
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
        #expect(rig.store.saves == saves)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(rig.controller.notices.contains(.unsettled))
    }

    @Test("without Accessibility a request is refused, names Accessibility and posts nothing (R2.g)", .tags(.negative))
    func noAccessibility() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout), accessibility: false)
        rig.note(.record)
        #expect(rig.controller.requestProfile(ProfileSample.workID, source: .menu) == .refused(.noAccessibility))
        #expect(await rig.settle())
        #expect(rig.controller.requestedProfile == nil)
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .profile, result: .refused(.noAccessibility)))
        #expect(rig.controller.notices.first == .needsAccessibility)
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
    }

    @Test("a profile the bar already matches is in use at once, with no drag (R2.h)")
    func alreadyMatches() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: LayoutRig.standardLayout))
        rig.note(.record)
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .profile, result: .done(drags: 0)))
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.store.profiles?.activeProfile == ProfileSample.workID)
    }

    @Test(
        "Stop after the second of three drags posts no more, keeps the old profile and marks the layout unsettled (R2.i)",
        .tags(.negative))
    func stop() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.allAlwaysHidden))
        rig.note(.record)
        rig.dragger.holdsDrag = 2
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        var waited = 0
        while !rig.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
        rig.controller.cancel()
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.controller.lastArrangement != nil })
        #expect(
            rig.controller.lastArrangement == LastArrangement(kind: .profile, result: .failed(.cancelled, drags: 2)))
        #expect(rig.dragger.drags.count == 2)
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(rig.controller.requestedProfile == nil)
    }

    @Test(
        "a switch whose profile is deleted while it runs saves nothing and leaves the moved bar unsettled (R2, INV2)",
        .tags(.negative))
    func deletedWhileSwitching() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        var waited = 0
        while !rig.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
        #expect(rig.controller.switchingTo == ProfileSample.workID)
        rig.controller.updateProfiles { $0.profiles.removeAll { $0.id == ProfileSample.workID } }
        let saves = rig.store.saves
        rig.dragger.resume()
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .profile, result: .done(drags: 1)))
        #expect(rig.controller.switchingTo == nil)
        #expect(rig.store.saves == saves)
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
        #expect(rig.store.profiles?.active?.arrangement == LayoutRig.standardLayout)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(rig.controller.notices.contains(.unsettled))
    }

    @Test("New Profile saves the bar as it is as a new profile, in use, with no drag (R1.b)")
    func newProfile() async {
        let rig = LayoutRig()
        rig.note(.record)
        #expect(rig.controller.newProfile(ProfileDraft(name: "Work", symbol: "briefcase")) == nil)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .newProfile, result: .done(drags: 0)))
        #expect(rig.store.profiles?.profiles.map(\.name) == ["Everyday", "Work"])
        let work = rig.store.profiles?.active
        #expect(work?.name == "Work")
        #expect(work?.symbol == "briefcase")
        #expect(work?.arrangement == LayoutRig.standardLayout)
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test(
        "New Profile is refused while an item is known only by its place, or without Accessibility (R1.e)",
        .tags(.negative))
    func newProfileRefused() async {
        let unnamed = LayoutRig(
            bar: FakeArrangeBar([
                .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .own(.hiddenDivider),
                .own(.hiddenExtension), .own(.icon), .item("a"), .item("a"),
            ]), saved: nil)
        unnamed.note(.record)
        #expect(unnamed.controller.newProfile(ProfileDraft(name: "Work", symbol: "briefcase")) == .temporaryItems)
        #expect(unnamed.controller.switchBlock == .temporaryItems)
        let noAccess = LayoutRig(accessibility: false)
        noAccess.note(.record)
        #expect(noAccess.controller.newProfile(ProfileDraft(name: "Work", symbol: "briefcase")) == .noAccessibility)
        #expect(await noAccess.settle())
        #expect(noAccess.store.profiles?.profiles.count == 1)
    }
}

@Suite("Locked profiles")
struct ProfileLockTests {
    private func key(_ name: String) -> ItemKey { ProfileSample.key(name) }

    @Test("an item ⌘-dragged away from a locked profile is moved back at the next reading, and nothing is saved (R5.a)")
    func movedBack() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.record)
        rig.bar.slots.swapAt(7, 8)
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .moveBack, result: .done(drags: 1)))
        #expect(Array(rig.bar.slots[7...8]) == [.item("a"), .item("b")])
        #expect(rig.store.saves == 0)
        #expect(rig.controller.notices.contains(.movedBack("Everyday")))
    }

    @Test(
        "an item ⌘-dragged away from a locked profile moves back even while .unsettled (<25 s), not while collapsed (review F6)"
    )
    func movedBackWhileUnsettled() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.hold([.unsettled]))
        rig.bar.slots.swapAt(7, 8)
        rig.note(.hold([.zonesCollapsed, .unsettled]))
        #expect(await rig.settle())
        #expect(rig.controller.lastArrangement == nil)

        rig.note(.hold([.unsettled]))
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .moveBack, result: .done(drags: 1)))
        #expect(Array(rig.bar.slots[7...8]) == [.item("a"), .item("b")])
        #expect(rig.store.saves == 0)
    }

    @Test("a move back that is refused is not tried again for the same arrangement (R5.c)", .tags(.negative))
    func noSecondTry() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.record)
        rig.bar.slots.swapAt(7, 8)
        rig.conditions.current = DragConditions(zoomOn: true)
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        rig.note(.record)
        #expect(await rig.settle())
        let runs = rig.events.filter { event in
            if case .finished(.moveBack, _) = event { true } else { false }
        }
        #expect(runs.count == 1)
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test(
        "a locked profile refuses Settings' moves, groups and Keep This Layout, naming the lock (R5.d)",
        .tags(.negative))
    func editsRefused() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.record)
        #expect(rig.controller.editBlock == .locked)
        rig.controller.move(key("a"), to: .hidden)
        #expect(rig.controller.pendingEdits.isEmpty)
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .settings, result: .refused(.locked)))
        rig.controller.keepThisLayout()
        #expect(await rig.settle())
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .keep, result: .refused(.locked)))
        #expect(rig.dragger.drags.isEmpty)
        #expect(ZoneWellsModel(layout: rig.controller, ownItems: nil).acceptsItems == false)
    }

    @Test("a new item goes to the zone for new items, and a locked profile does not record it (R5.e)")
    func newItemWhileLocked() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.insert(.item("n"), at: 0)
        let rig = LayoutRig(bar: bar, profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.record)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .placement, result: .done(drags: 1)))
        #expect(rig.store.saves == 0)
        #expect(rig.store.profiles?.active?.arrangement.contains(key("n")) == false)
    }

    @Test("a locked profile still switches to another (R5.b)")
    func lockedStillSwitches() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true))
        rig.note(.record)
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.store.profiles?.activeProfile == ProfileSample.workID)
        #expect(rig.store.profiles?.profile(LayoutRig.everydayID)?.arrangement == LayoutRig.standardLayout)
    }

    @Test("onProfilesChanged reports lock and profile changes immediately for drag monitoring (SPEC-5 R5)")
    func lockNotifiesMonitor() {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        var lockedStates: [Bool] = []
        rig.controller.onProfilesChanged = { lockedStates.append($0?.active?.locked == true) }
        rig.controller.updateProfiles { $0 = $0.updating(LayoutRig.everydayID) { $0.locked = true } }
        rig.controller.updateProfiles { $0 = $0.updating(LayoutRig.everydayID) { $0.locked = false } }
        #expect(lockedStates == [true, false])
    }
}

@Suite("Focus Mode and Clean Setup")
struct ProfileModeTests {
    private func key(_ name: String) -> ItemKey { ProfileSample.key(name) }

    @Test("Focus Mode moves the unlisted Visible items to Hidden and pauses saving with the mode on (R6.a)")
    func focusModeOn() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        let saves = rig.store.saves
        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .focusMode, result: .done(drags: 1)))
        #expect(rig.bar.slots[3] == .item("b"))
        #expect(rig.store.saves == saves)
        #expect(rig.settings.settings.profiles.mode == .focusMode)
        #expect(rig.settings.settings.layoutUnsettled)
        #expect(rig.controller.mode == .focusMode)
        #expect(rig.controller.notices.contains(.mode(.focusMode)))
        #expect(!rig.controller.notices.contains(.unsettled))
    }

    @Test("after a restart with Focus Mode on, saving stays paused and Turn Off applies the profile again (R6.b)")
    func focusModeAfterRestart() async {
        let bar = FakeArrangeBar.standard()
        bar.slots.swapAt(3, 7)
        var settings = NookBarSettings.defaults
        settings.layoutUnsettled = true
        settings.profiles.mode = .focusMode
        let rig = LayoutRig(
            bar: bar, profiles: ProfileSample.set(work: ProfileSample.workLayout), settings: settings)
        rig.note(.hold([.recordingPaused]))
        #expect(rig.controller.notices.contains(.mode(.focusMode)))
        #expect(rig.controller.setFocusMode(false) == nil)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement?.kind == .restore)
        #expect(rig.settings.settings.profiles.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
    }

    @Test("without Accessibility Focus Mode is refused and nothing changes (R6.d)", .tags(.negative))
    func focusModeNoAccessibility() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout), accessibility: false)
        rig.note(.record)
        #expect(rig.controller.setFocusMode(true) == .noAccessibility)
        #expect(await rig.settle())
        #expect(rig.settings.settings.profiles.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.dragger.drags.isEmpty)
    }

    @Test("while a mode is on, Settings' moves and Keep This Layout are refused with the mode (R6.f)", .tags(.negative))
    func editsRefusedInMode() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        rig.controller.setFocusMode(true)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        let saves = rig.store.saves
        #expect(rig.controller.editBlock == .modeOn)
        rig.controller.move(key("a"), to: .hidden)
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .settings, result: .refused(.modeOn)))
        rig.controller.keepThisLayout()
        #expect(await rig.settle())
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .keep, result: .refused(.modeOn)))
        #expect(rig.store.saves == saves)
        #expect(rig.settings.settings.layoutUnsettled)
    }

    @Test("Focus Mode turned on during Clean Setup replaces it (R6.g)")
    func focusModeReplacesCleanSetup() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        #expect(rig.controller.startCleanSetup() == nil)
        #expect(await rig.settle { rig.controller.mode == .cleanSetup })
        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .focusMode })
        #expect(rig.settings.settings.profiles.mode == .focusMode)
        #expect(rig.bar.slots.contains(.item("a")))
    }

    @Test(
        "Clean Setup puts every movable item in Always Hidden and touches no profile, one named Clean Setup either (R7.a, R7.b)"
    )
    func cleanSetup() async {
        let named = Profile(id: ProfileSample.homeID, name: "Clean Setup", arrangement: LayoutRig.standardLayout)
        let profiles = ProfileSample.set(work: ProfileSample.workLayout, more: [named])
        let rig = LayoutRig(profiles: profiles)
        rig.note(.record)
        #expect(rig.controller.startCleanSetup() == nil)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .cleanSetup, result: .done(drags: 3)))
        let divider = rig.bar.slots.firstIndex(of: .own(.alwaysHiddenDivider)) ?? 0
        #expect(
            rig.bar.slots[..<divider].compactMap { slot -> String? in
                if case .item(let name) = slot { name } else { nil }
            }.sorted() == ["a", "b", "h", "x"])
        #expect(rig.store.profiles == profiles)
        #expect(rig.settings.settings.profiles.mode == .cleanSetup)
    }

    @Test(
        "R3.g of SPEC-FURL-2026-11-21-001: the zones count Always hidden against the profile in use's layout, and against none while Clean Setup is on or the layout holds no key",
        .tags(.negative))
    func savedArrangementForTheZones() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        #expect(rig.controller.savedArrangement == LayoutRig.standardLayout)
        rig.note(.record)
        #expect(rig.controller.startCleanSetup() == nil)
        #expect(await rig.settle { rig.controller.mode == .cleanSetup })
        #expect(rig.controller.savedArrangement == nil)
        let empty = Profile(id: LayoutRig.everydayID, name: "Everyday", arrangement: Arrangement())
        let blank = LayoutRig(profiles: ProfileSet(profiles: [empty], activeProfile: LayoutRig.everydayID))
        #expect(blank.controller.savedArrangement == nil)
    }

    @Test("a drag during Clean Setup is not recorded, and Done applies the profile again (R7.d, R7.e)")
    func cleanSetupDone() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        rig.controller.startCleanSetup()
        #expect(await rig.settle { rig.controller.mode == .cleanSetup })
        let saves = rig.store.saves
        rig.bar.slots.swapAt(0, 1)
        rig.note(.record)
        #expect(rig.store.saves == saves)
        rig.controller.endCleanSetup()
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .restore })
        #expect(rig.controller.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.store.saves == saves)
    }

    @Test(
        "a mode in a hand-edited settings.json without the unsettled flag still saves nothing (R10)", .tags(.negative))
    func modeWithoutFlagSavesNothing() {
        let bar = FakeArrangeBar.standard()
        bar.slots.swapAt(7, 8)
        var settings = NookBarSettings.defaults
        settings.profiles.mode = .focusMode
        let rig = LayoutRig(bar: bar, profiles: ProfileSample.set(work: ProfileSample.workLayout), settings: settings)
        rig.note(.record)
        #expect(rig.store.saves == 0)
        #expect(rig.controller.mode == .focusMode)
    }

    @Test("a reading that matches the profile does not end a mode; Restore does (R10)", .tags(.negative))
    func matchingReadingKeepsMode() async {
        let rig = LayoutRig(
            profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a"), key("b")]))
        rig.note(.record)
        rig.controller.setFocusMode(true)
        #expect(await rig.settle { rig.controller.lastArrangement != nil })
        #expect(rig.controller.lastArrangement == LastArrangement(kind: .focusMode, result: .done(drags: 0)))
        #expect(rig.controller.mode == .focusMode)
        rig.note(.hold([.recordingPaused]))
        #expect(rig.controller.mode == .focusMode)
        #expect(rig.settings.settings.layoutUnsettled)
        rig.controller.restore()
        #expect(await rig.settle { rig.controller.lastArrangement?.kind == .restore })
        #expect(rig.controller.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
    }

    @Test(
        "with a mode left on and no profile in use, Turn Off, Done and Restore end it at once, with no drag (R10)",
        .tags(.negative))
    func modeWithoutProfileEnds() async {
        for end in ["turn-off", "done", "restore"] {
            var settings = NookBarSettings.defaults
            settings.layoutUnsettled = true
            settings.profiles.mode = end == "done" ? .cleanSetup : .focusMode
            let rig = LayoutRig(saved: nil, settings: settings)
            rig.note(.hold([.recordingPaused]))
            #expect(rig.controller.mode != nil, "\(end)")
            switch end {
            case "turn-off":
                #expect(rig.controller.setFocusMode(false) == nil)
            case "done":
                #expect(rig.controller.endCleanSetup() == nil)
            default:
                rig.controller.restore()
            }
            #expect(await rig.settle())
            #expect(rig.controller.mode == nil, "\(end)")
            #expect(!rig.settings.settings.layoutUnsettled, "\(end)")
            #expect(rig.dragger.drags.isEmpty, "\(end)")
        }
    }

    @Test(
        "a second press before Focus Mode's run begins turns it off: its start is dropped, with no drag and no Restore (R6.e; R1.e of SPEC-FURL-2026-11-13-004)"
    )
    func secondPressWhileStarting() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(rig.controller.mode == nil)
        #expect(rig.controller.comingMode == .focusMode)
        #expect(rig.controller.setFocusMode(false) == nil)
        #expect(rig.controller.comingMode == nil)
        // The runner starts on the next turn of the main actor: give it the time to run whatever it still holds.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await rig.settle())
        #expect(rig.dragger.drags.isEmpty)
        #expect(rig.controller.lastArrangement == nil)
        #expect(rig.events.contains(.droppedStart(.focusMode)))
        #expect(!rig.events.contains { Self.ran($0, .focusMode) || Self.ran($0, .restore) })
        #expect(rig.controller.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.store.profiles?.active?.arrangement == LayoutRig.standardLayout)
    }

    /// Whether `event` shows a run of `kind` planned or finished.
    private static func ran(_ event: LayoutEvent, _ kind: ArrangeJob.Kind) -> Bool {
        switch event {
        case .planned(let planned, _, _): planned == kind
        case .finished(let finished, _): finished == kind
        default: false
        }
    }

    /// Waits until the held drag of the run under way waits in the fake dragger.
    private func heldDrag(_ rig: LayoutRig) async {
        var waited = 0
        while !rig.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
    }

    @Test(
        "Turn Off while Focus Mode waits behind a switch drops its start: neither it nor a Restore runs (R1.a of SPEC-FURL-2026-11-13-004)"
    )
    func turnOffDropsAWaitingFocusMode() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        await heldDrag(rig)
        #expect(rig.dragger.waiting)
        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(rig.controller.comingMode == .focusMode)
        #expect(rig.controller.setFocusMode(false) == nil)
        #expect(rig.controller.comingMode == nil)
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.store.profiles?.activeProfile == ProfileSample.workID })
        #expect(rig.events.contains(.droppedStart(.focusMode)))
        #expect(!rig.events.contains { Self.ran($0, .focusMode) || Self.ran($0, .restore) })
        #expect(rig.controller.mode == nil)
        #expect(rig.controller.lastArrangement?.kind == .profile)
    }

    @Test("Done while Clean Setup waits behind a switch drops its start (R1.b of SPEC-FURL-2026-11-13-004)")
    func doneDropsAWaitingCleanSetup() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        rig.controller.requestProfile(ProfileSample.workID, source: .settings)
        await heldDrag(rig)
        #expect(rig.controller.startCleanSetup() == nil)
        #expect(rig.controller.comingMode == .cleanSetup)
        #expect(rig.controller.endCleanSetup() == nil)
        #expect(rig.controller.comingMode == nil)
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.store.profiles?.activeProfile == ProfileSample.workID })
        #expect(rig.events.contains(.droppedStart(.cleanSetup)))
        #expect(!rig.events.contains { Self.ran($0, .cleanSetup) || Self.ran($0, .restore) })
        #expect(rig.controller.mode == nil)
    }

    @Test(
        "with Clean Setup's run under way, Turn Off of a Focus Mode queued behind it leaves Clean Setup on (R1.c of SPEC-FURL-2026-11-13-004)"
    )
    func turnOffKeepsTheOtherMode() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        #expect(rig.controller.startCleanSetup() == nil)
        await heldDrag(rig)
        #expect(rig.controller.mode == .cleanSetup)
        #expect(rig.controller.setFocusMode(true) == nil)
        #expect(rig.controller.setFocusMode(false) == nil)
        #expect(rig.controller.comingMode == .cleanSetup)
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.controller.lastArrangement?.kind == .cleanSetup })
        #expect(rig.events.contains(.droppedStart(.focusMode)))
        #expect(!rig.events.contains { Self.ran($0, .focusMode) || Self.ran($0, .restore) })
        #expect(rig.controller.mode == .cleanSetup)
        #expect(rig.settings.settings.layoutUnsettled)
    }

    @Test(
        "Turn Off while Focus Mode's run is under way still restores the profile after it (R1.d of SPEC-FURL-2026-11-13-004, U1)",
        .tags(.negative))
    func turnOffDuringTheRunRestores() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.workLayout, focusAllowlist: [key("a")]))
        rig.note(.record)
        rig.dragger.holdsDrag = 1
        #expect(rig.controller.setFocusMode(true) == nil)
        await heldDrag(rig)
        #expect(rig.controller.mode == .focusMode)
        #expect(rig.controller.setFocusMode(false) == nil)
        rig.dragger.resume()
        #expect(await rig.settle(seconds: 5) { rig.controller.lastArrangement?.kind == .restore })
        #expect(rig.events.contains { Self.ran($0, .focusMode) })
        #expect(rig.controller.lastArrangement?.result == .done(drags: 1))
        #expect(!rig.events.contains(.droppedStart(.focusMode)))
        #expect(rig.controller.mode == nil)
        #expect(!rig.settings.settings.layoutUnsettled)
        #expect(rig.store.profiles?.active?.arrangement == LayoutRig.standardLayout)
    }
}
