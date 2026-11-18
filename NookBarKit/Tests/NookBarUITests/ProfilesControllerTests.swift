import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The files of Export… and Import… in memory: what was written where, and what a read gives or throws.
final class FakeProfileFiles: ProfileFileAccessing, @unchecked Sendable {
    var files: [URL: Data] = [:]
    var readError: (any Error)?
    private(set) var reads: [(url: URL, limit: Int)] = []

    func read(_ url: URL, limit: Int) throws -> Data {
        reads.append((url, limit))
        if let readError {
            throw readError
        }
        guard let data = files[url] else { throw CocoaError(.fileReadNoSuchFile) }
        return data
    }

    func write(_ data: Data, to url: URL) throws {
        files[url] = data
    }
}

/// Settings › Profiles' model over the layout controller of the fake bar (R1, R3, R4, R6, R8, R9 of
/// SPEC-FURL-2026-11-09-010).
@Suite("Profiles controller")
struct ProfilesControllerTests {
    final class Rig {
        let layout: LayoutRig
        let files = FakeProfileFiles()
        let controller: ProfilesController
        var attention = 0
        var deleted: [UUID] = []

        init(_ layout: LayoutRig) {
            self.layout = layout
            var next: UInt8 = 100
            controller = ProfilesController(
                layout: layout.controller, settings: layout.settings, files: files,
                newID: {
                    next += 1
                    return ProfileSample.id(next)
                })
            controller.onNeedsAttention = { [unowned self] in self.attention += 1 }
            controller.onDeleted = { [unowned self] in self.deleted.append($0) }
        }

        var store: FakeLayoutStore { layout.store }
    }

    private let file = URL(fileURLWithPath: "/nowhere/NookBar Profiles.json")

    private func rig(
        _ profiles: ProfileSet? = ProfileSample.set(work: ProfileSample.workLayout), accessibility: Bool = true
    )
        -> Rig
    {
        let layout = LayoutRig(profiles: profiles, accessibility: accessibility)
        layout.note(.record)
        return Rig(layout)
    }

    @Test("New Profile checks the name and saves the bar as a profile in use (R1.b)")
    func create() async {
        let rig = rig()
        #expect(rig.controller.create(name: "  Home  ", symbol: "house") == nil)
        #expect(await rig.layout.settle { rig.store.profiles?.profiles.count == 3 })
        #expect(rig.controller.active?.name == "Home")
        #expect(rig.controller.active?.symbol == "house")
    }

    @Test(
        "an empty name, 65 characters, a 51st profile or a symbol outside the list are refused (R1.c, R1.d)",
        .tags(.negative))
    func createRefused() {
        let rig = rig()
        #expect(rig.controller.create(name: "   ", symbol: "house") == .name(.empty))
        #expect(rig.controller.create(name: String(repeating: "x", count: 65), symbol: "house") == .name(.tooLong))
        #expect(rig.controller.message == .name(.tooLong))
        let full = Rig(LayoutRig(profiles: ProfileSet(profiles: (0..<50).map { Profile(name: "P\($0)") })))
        #expect(full.controller.create(name: "Fifty-one", symbol: "house") == .limitReached)
        #expect(full.store.saves == 0)
        #expect(rig.store.saves == 0)
    }

    @Test("Rename keeps the shortcut's profile and refuses a bad name; the symbol and the lock change at once (R1.d)")
    func renameSymbolLock() {
        let rig = rig()
        #expect(rig.controller.rename(ProfileSample.workID, to: "Office") == nil)
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.name == "Office")
        #expect(rig.controller.rename(ProfileSample.workID, to: String(repeating: "x", count: 65)) == .name(.tooLong))
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.name == "Office")
        rig.controller.setSymbol(ProfileSample.workID, "airplane")
        rig.controller.setLocked(ProfileSample.workID, true)
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.symbol == "airplane")
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.locked == true)
        rig.controller.setSymbol(ProfileSample.workID, "trash")
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.symbol == "airplane")
    }

    @Test("the profile in use cannot be deleted; another one goes with its shortcut (R1.f)", .tags(.negative))
    func delete() {
        let rig = rig()
        #expect(rig.controller.delete(LayoutRig.everydayID) == .activeProfile)
        #expect(rig.store.profiles?.profiles.count == 2)
        #expect(rig.controller.delete(ProfileSample.workID) == nil)
        #expect(rig.store.profiles?.profiles.map(\.name) == ["Everyday"])
        #expect(rig.deleted == [ProfileSample.workID])
    }

    @Test(
        "Delete… refuses the profile a switch moves to, also once another one is asked for (R1, R2)", .tags(.negative))
    func deleteRefusedWhileSwitching() async {
        let home = Profile(id: ProfileSample.homeID, name: "Home", arrangement: LayoutRig.standardLayout)
        let rig = rig(ProfileSample.set(work: ProfileSample.workLayout, more: [home]))
        rig.layout.dragger.holdsDrag = 1
        rig.controller.request(ProfileSample.workID, source: .settings)
        var waited = 0
        while !rig.layout.dragger.waiting, waited < 2000 {
            try? await Task.sleep(for: .milliseconds(1))
            waited += 1
        }
        rig.controller.request(ProfileSample.homeID, source: .shortcut)
        #expect(rig.layout.controller.requestedProfile == ProfileSample.homeID)
        #expect(!rig.controller.canDelete(ProfileSample.workID))
        #expect(rig.controller.delete(ProfileSample.workID) == .activeProfile)
        #expect(rig.store.profiles?.profile(ProfileSample.workID) != nil)
        #expect(rig.deleted.isEmpty)
        rig.layout.dragger.resume()
        #expect(await rig.layout.settle(seconds: 5) { rig.store.profiles?.activeProfile == ProfileSample.homeID })
        #expect(rig.controller.canDelete(ProfileSample.workID))
    }

    @Test(
        "while no profile is in use Settings › Profiles says Everyday comes next, or at 50 profiles that 50 is the most (R1, R1.g)",
        .tags(.negative))
    func noProfileInUse() {
        #expect(rig().controller.noProfileInUse == nil)
        let imported = ProfileSet(profiles: [
            Profile(id: ProfileSample.homeID, name: "Home", arrangement: LayoutRig.standardLayout)
        ])
        #expect(Rig(LayoutRig(profiles: imported)).controller.noProfileInUse == .everydayNext)
        let fifty = ProfileSet(
            profiles: (0..<ProfileRules.mostProfiles).map { index in
                Profile(
                    id: ProfileSample.id(UInt8(10 + index)), name: "Imported \(index)",
                    arrangement: LayoutRig.standardLayout)
            })
        let full = Rig(LayoutRig(profiles: fifty))
        full.layout.note(.record)
        #expect(full.store.profiles?.profiles.count == ProfileRules.mostProfiles)
        #expect(full.store.profiles?.activeProfile == nil)
        #expect(full.controller.noProfileInUse == .limitReached)
    }

    @Test("the Focus Mode list of the profile in use takes and drops an item (R6)")
    func focusList() {
        let rig = rig()
        rig.controller.setKept(ProfileSample.key("a"), true)
        #expect(rig.controller.active?.focusAllowlist == [ProfileSample.key("a")])
        rig.controller.setKept(ProfileSample.key("a"), false)
        #expect(rig.controller.active?.focusAllowlist == [])
    }

    @Test("SPEC-002 R4.a, R4.b: saveAppearance and clearProfileAppearance update the target profile in profiles.json")
    func saveAndClearProfileAppearance() {
        let rig = rig()
        let appearance = ProfileAppearance(style: StylePreset.obsidianSplit.style, layoutMode: .splitBar)
        rig.controller.saveAppearance(appearance, to: ProfileSample.workID)
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.appearance == appearance)
        rig.controller.clearProfileAppearance(ProfileSample.workID)
        #expect(rig.store.profiles?.profile(ProfileSample.workID)?.appearance == nil)
    }

    @Test("Import… adds a file's profiles with new IDs, in use as before, and Export… writes them all (R4.a)")
    func importAndExport() async throws {
        let rig = rig()
        rig.controller.exportProfiles(to: file)
        #expect(rig.controller.message == .exported(2))
        let written = try #require(rig.files.files[file])
        rig.controller.importProfiles(from: file)
        #expect(rig.files.reads.last?.limit == 1_048_576)
        #expect(rig.controller.message == .imported(2))
        #expect(rig.store.profiles?.profiles.map(\.name) == ["Everyday", "Work", "Everyday", "Work"])
        #expect(rig.store.profiles?.activeProfile == LayoutRig.everydayID)
        #expect(Set(rig.store.profiles?.profiles.map(\.id) ?? []).count == 4)
        #expect(rig.layout.dragger.drags.isEmpty)
        #expect(!written.isEmpty)
    }

    @Test(
        "a file that is too large, unreadable or refused changes nothing and says why (R4.c, R4.d)",
        .tags(.negative))
    func importRefused() {
        let rig = rig()
        let saves = rig.store.saves
        rig.files.readError = ProfileImportError.tooLarge
        rig.controller.importProfiles(from: file)
        #expect(rig.controller.message == .importFailed(.tooLarge))
        rig.files.readError = nil
        rig.files.files[file] = Data(#"{"format": "nookbar-profiles", "version": 2, "profiles": []}"#.utf8)
        rig.controller.importProfiles(from: file)
        #expect(rig.controller.message == .importFailed(.unsupportedVersion(2)))
        rig.controller.importProfiles(from: URL(fileURLWithPath: "/nowhere/gone.json"))
        #expect(rig.controller.message == .fileFailed)
        #expect(rig.store.saves == saves)
    }

    @Test("profiles imported into a Mac with none are not in use, and the next reading adds Everyday (R4.a, R1)")
    func importIntoEmptyMac() async throws {
        let source = rig()
        source.controller.exportProfiles(to: file)
        let empty = Rig(LayoutRig(saved: nil))
        let exported = try #require(source.files.files[file])
        empty.files.files[file] = exported
        empty.controller.importProfiles(from: file)
        #expect(empty.store.profiles?.profiles.count == 2)
        #expect(empty.store.profiles?.active == nil)
        empty.layout.note(.record)
        #expect(empty.store.profiles?.profiles.map(\.name) == ["Everyday", "Work", "Everyday"])
        #expect(empty.store.profiles?.active?.arrangement == LayoutRig.standardLayout)
    }

    @Test("a Focus turning on requests its profile and stores the one in use; a second keeps it (R3.a, R3.b)")
    func focusFilterOn() async {
        let home = Profile(id: ProfileSample.homeID, name: "Home", arrangement: LayoutRig.standardLayout)
        let rig = rig(ProfileSample.set(work: ProfileSample.workLayout, more: [home]))
        #expect(rig.controller.focusFilter(ProfileSample.workID) == .done)
        #expect(rig.layout.controller.requestedProfile == ProfileSample.workID)
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == LayoutRig.everydayID)
        #expect(rig.layout.settings.flushes > 0)
        #expect(await rig.layout.settle { rig.store.profiles?.activeProfile == ProfileSample.workID })
        #expect(rig.controller.focusFilter(ProfileSample.homeID) == .done)
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == LayoutRig.everydayID)
        #expect(rig.attention == 0)
    }

    @Test("a Focus turning off returns to the stored profile and forgets it (R3.d)")
    func focusFilterOff() async {
        var settings = NookBarSettings.defaults
        settings.profiles.focusFilterReturn = LayoutRig.everydayID
        var profiles = ProfileSample.set(work: ProfileSample.workLayout)
        profiles.activeProfile = ProfileSample.workID
        let layout = LayoutRig(bar: .standard(), profiles: profiles, settings: settings)
        layout.note(.record)
        let rig = Rig(layout)
        #expect(rig.controller.focusFilter(nil) == .done)
        #expect(rig.layout.controller.requestedProfile == LayoutRig.everydayID)
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == nil)
    }

    @Test("a deleted filter profile is not found and nothing moves (R3.e)", .tags(.negative))
    func focusFilterNotFound() async {
        let rig = rig()
        #expect(rig.controller.focusFilter(ProfileSample.id(99)) == .notFound)
        #expect(rig.layout.controller.requestedProfile == nil)
        #expect(rig.controller.message == .focusFilterMissing)
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == nil)
    }

    @Test(
        "without Accessibility a Focus turning on stores nothing, says why and opens no window (R3.f)",
        .tags(.negative))
    func focusFilterRefused() {
        let rig = rig(accessibility: false)
        #expect(rig.controller.focusFilter(ProfileSample.workID) == .done)
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == nil)
        #expect(rig.controller.message == .refused(.noAccessibility))
        #expect(rig.attention == 0)
    }

    @Test("a deleted return profile gives the first profile with a notice (R3.g)", .tags(.negative))
    func focusFilterFirstInstead() {
        var settings = NookBarSettings.defaults
        settings.profiles.focusFilterReturn = ProfileSample.id(99)
        var profiles = ProfileSample.set(work: ProfileSample.workLayout)
        profiles.activeProfile = ProfileSample.workID
        let layout = LayoutRig(profiles: profiles, settings: settings)
        layout.note(.record)
        let rig = Rig(layout)
        #expect(rig.controller.focusFilter(nil) == .done)
        #expect(rig.layout.controller.requestedProfile == LayoutRig.everydayID)
        #expect(rig.controller.message == .returnedToFirst("Everyday"))
        #expect(rig.layout.settings.settings.profiles.focusFilterReturn == nil)
    }

    @Test(
        "with nothing stored, a Focus with no profile does nothing, says nothing and writes nothing (R3.h)",
        .tags(.negative))
    func focusFilterNothing() {
        let rig = rig()
        let updates = rig.layout.settings.updates
        #expect(rig.controller.focusFilter(nil) == .done)
        #expect(rig.layout.controller.requestedProfile == nil)
        #expect(rig.controller.message == nil)
        #expect(rig.layout.settings.updates == updates)
    }

    @Test(
        "a request from the menu or a shortcut that is refused opens Settings › Profiles; one from Settings does not (Q9)",
        .tags(.negative))
    func refusedRequests() {
        let rig = rig(accessibility: false)
        rig.controller.request(ProfileSample.workID, source: .menu)
        rig.controller.request(ProfileSample.workID, source: .shortcut)
        rig.controller.request(ProfileSample.workID, source: .settings)
        #expect(rig.attention == 2)
        #expect(rig.controller.message == .refused(.noAccessibility))
        // Focus Mode and Clean Setup from the menu, a shortcut or a widget say why in Settings › Profiles too.
        rig.controller.toggleFocusMode(from: .menu)
        rig.controller.startCleanSetup(from: .shortcut)
        rig.controller.setFocusMode(true, from: .settings)
        #expect(rig.attention == 4)
    }

    @Test(
        "R5.e of slice 12: a refused request from AppleScript, Shortcuts or a link opens no window; the caller gets it",
        .tags(.negative))
    func automationRefusals() {
        let rig = rig(accessibility: false)
        #expect(rig.controller.request(ProfileSample.workID, source: .automation) == .refused(.noAccessibility))
        #expect(rig.controller.toggleFocusMode(from: .automation) == .noAccessibility)
        #expect(rig.attention == 0)
        #expect(rig.controller.message == .refused(.noAccessibility))
    }

    @Test("the log's profile lines hold case names and counts, never a profile's name (R9, INV3)", .tags(.negative))
    func logLinesHoldNoName() async {
        let canary = "canary\(UInt32.random(in: 1000...9999))"
        let rig = rig()
        var lines: [String] = []
        rig.controller.onEvent = { lines.append($0.logLine) }
        rig.layout.controller.onEvent = { lines.append($0.logLine) }
        rig.controller.create(name: canary, symbol: "house")
        #expect(await rig.layout.settle { rig.store.profiles?.profiles.count == 3 })
        rig.controller.rename(ProfileSample.workID, to: canary + " 2")
        rig.controller.setLocked(ProfileSample.workID, true)
        rig.controller.exportProfiles(to: file)
        rig.controller.importProfiles(from: file)
        rig.controller.request(ProfileSample.workID, source: .shortcut)
        #expect(await rig.layout.settle { rig.layout.controller.lastArrangement?.kind == .profile })
        rig.controller.focusFilter(ProfileSample.id(99))
        #expect(lines.count >= 6)
        #expect(!lines.contains { $0.contains(canary) || $0.contains("Work") || $0.contains("briefcase") })
    }

    @Test("Copy Diagnostics' line counts the profiles and names the mode, never a name (R9.b)")
    func diagnostics() {
        var settings = NookBarSettings.defaults
        settings.profiles.mode = .focusMode
        settings.layoutUnsettled = true
        let home = Profile(id: ProfileSample.homeID, name: "Home")
        let layout = LayoutRig(
            profiles: ProfileSample.set(work: ProfileSample.workLayout, everydayLocked: true, more: [home]),
            settings: settings)
        let rig = Rig(layout)
        #expect(
            rig.controller.diagnostics.line
                == "Profiles: 3, active locked, switching no, mode focus-mode, Focus filter return none")
    }

    @Test("the icon's menu lists the profiles, the one in use checked, and a choice requests it (R2.j)")
    func menu() async throws {
        let rig = rig()
        let menu = try #require(rig.controller.menu)
        #expect(menu.entries.map(\.name) == ["Everyday", "Work"])
        #expect(menu.entries.map(\.active) == [true, false])
        #expect(menu.entries.map(\.symbol) == ["menubar.rectangle", "briefcase"])
        menu.choose(ProfileSample.workID)
        #expect(rig.layout.controller.requestedProfile == ProfileSample.workID)
        let none = Rig(LayoutRig(saved: nil))
        #expect(none.controller.menu == nil)
    }

    @Test("the icon's menu shows Focus Mode on while it starts, and a second press turns it off (R2.j, R6.e)")
    func focusModeSecondPress() async {
        let rig = rig()
        rig.controller.toggleFocusMode(from: .shortcut)
        #expect(rig.controller.menu?.mode == .focusMode)
        rig.controller.toggleFocusMode(from: .shortcut)
        #expect(rig.controller.menu?.mode == nil)
        // The second press came before Focus Mode's run began, so its start is dropped and nothing runs
        // (R1.e of SPEC-FURL-2026-11-13-004).
        try? await Task.sleep(for: .milliseconds(200))
        #expect(await rig.layout.settle())
        #expect(rig.layout.events.contains(.droppedStart(.focusMode)))
        #expect(rig.layout.controller.lastArrangement == nil)
        #expect(rig.layout.dragger.drags.isEmpty)
        #expect(rig.layout.controller.mode == nil)
        #expect(rig.attention == 0)
    }

    @Test("a Focus filter value before launching ends waits, and only the last one runs once it ends (R3.c)")
    func filterWaitsForLaunch() {
        let inbox = FocusFilterInbox()
        inbox.knowProfiles { [ProfileSample.workID, ProfileSample.homeID] }
        var seen: [UUID?] = []
        #expect(inbox.deliver(ProfileSample.workID) == .done)
        #expect(inbox.deliver(nil) == .done)
        #expect(inbox.deliver(ProfileSample.homeID) == .done)
        inbox.connect { id in
            seen.append(id)
            return .done
        }
        #expect(seen == [ProfileSample.homeID])
        #expect(inbox.deliver(nil) == .done)
        #expect(seen == [ProfileSample.homeID, nil])
    }

    @Test(
        "before launching ends, a filter profile NookBar does not hold is not found at once, and nothing waits (R3.e)",
        .tags(.negative))
    func filterNotFoundBeforeLaunch() {
        let inbox = FocusFilterInbox()
        inbox.knowProfiles { [ProfileSample.workID] }
        var seen: [UUID?] = []
        #expect(inbox.deliver(ProfileSample.id(99)) == .notFound)
        inbox.connect { id in
            seen.append(id)
            return .done
        }
        #expect(seen.isEmpty)
        // Before the runtime is built NookBar knows no profile yet, so the value waits.
        #expect(FocusFilterInbox().deliver(ProfileSample.id(99)) == .done)
    }

    @Test(
        "SPEC-003 R4.b & R4.c: duplicate creates unlocked Copy preserving appearance/arrangement without switching, and refuses at 50 profiles"
    )
    func duplicateProfileAndLimit() throws {
        let rig = rig()
        let originalActive = try #require(rig.controller.active?.id)
        let appearance = ProfileAppearance(
            style: MenuBarStyle(fill: .solid(.black), cornerRadius: 8), layoutMode: .pills)
        rig.controller.setLocked(ProfileSample.workID, true)
        rig.controller.saveAppearance(appearance, to: ProfileSample.workID)

        #expect(rig.controller.duplicate(ProfileSample.workID) == nil)
        #expect(rig.controller.profiles.count == 3)
        #expect(rig.controller.active?.id == originalActive)
        #expect(rig.controller.activeRuleProfileID == originalActive)

        let copy = try #require(rig.controller.profiles.first { $0.name == "Work Copy" })
        #expect(copy.id != ProfileSample.workID)
        #expect(!copy.locked)
        #expect(copy.symbol == "briefcase")
        #expect(copy.appearance == appearance)
        #expect(copy.arrangement == rig.controller.profiles.first { $0.id == ProfileSample.workID }?.arrangement)

        // R4.c (neg): At 50 profiles, duplicate refuses with .limitReached.
        let full = ProfileSet(profiles: (0..<50).map { Profile(id: ProfileSample.id(UInt8($0 + 10)), name: "P\($0)") })
        let fullRig = Rig(LayoutRig(profiles: full))
        #expect(fullRig.controller.duplicate(full.profiles[0].id) == .limitReached)
        #expect(fullRig.controller.profiles.count == 50)
    }

    @Test("focusRows excludes ownItem keys (spacer, group, widget) and setKept ignores them")
    func focusRowsExcludesOwnItems() {
        let spacerKey = ItemKey.ownItem(.spacer, id: UUID())
        let groupKey = ItemKey.ownItem(.group, id: UUID())
        let widgetKey = ItemKey.ownItem(.widget, id: UUID())
        let appKey = BarFixture.key("a")
        let profile = Profile(
            id: ProfileSample.id(1), name: "Everyday",
            arrangement: Arrangement(visible: [spacerKey, appKey, groupKey, widgetKey]))
        let rig = Rig(LayoutRig(profiles: ProfileSet(profiles: [profile], activeProfile: profile.id)))
        #expect(rig.controller.focusRows.map { $0.key } == [appKey])
        rig.controller.setKept(spacerKey, true)
        #expect(rig.controller.active?.focusAllowlist.isEmpty == true)
    }

    @Test(
        "R2-A1: activeRuleProfileID reflects in-flight layout.requestedProfile before physical drags conclude"
    )
    func activeRuleProfileTracksInFlightRequestedProfile() {
        let codingID = ProfileSample.id(33)
        let profiles = ProfileSample.set(
            work: ProfileSample.workLayout,
            more: [Profile(id: codingID, name: "Coding", symbol: "briefcase")])
        let rig = self.rig(profiles)
        defer { rig.layout.controller.stop() }

        #expect(rig.controller.requestForRule(ProfileSample.workID) == .accepted)
        #expect(rig.controller.active?.id == LayoutRig.everydayID)
        #expect(rig.controller.activeRuleProfileID == ProfileSample.workID)

        #expect(rig.controller.requestForRule(codingID) == .accepted)
        #expect(rig.controller.activeRuleProfileID == codingID)
    }
}
