import Foundation
import NookBarCore
import Testing

/// Slice 8's pure rules: names, symbols, where each run moves the bar, the Focus filter's steps and the diagnostics line
/// (R1, R3, R6, R7, R9 of SPEC-FURL-2026-11-09-010).
@Suite("Profile rules")
struct ProfileRulesTests {
    private func key(_ name: String) -> ItemKey {
        ItemKey(text: "com.example." + name)!
    }

    private func id(_ last: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, last))
    }

    @Test("a name keeps 1 to 64 characters without the white space at both ends (R1)")
    func names() {
        #expect(ProfileRules.name("  Work  ") == .success("Work"))
        #expect(ProfileRules.name(String(repeating: "é", count: 64)) == .success(String(repeating: "é", count: 64)))
        #expect(ProfileRules.name("Đi làm 🧑‍💻") == .success("Đi làm 🧑‍💻"))
    }

    @Test(
        "an empty name, one of only spaces, one of 65 characters or one with a control character is refused (R1.d)",
        .tags(.negative))
    func badNames() {
        #expect(ProfileRules.name("") == .failure(.empty))
        #expect(ProfileRules.name("   \n ") == .failure(.empty))
        #expect(ProfileRules.name(String(repeating: "a", count: 65)) == .failure(.tooLong))
        #expect(ProfileRules.name("Work\tLate") == .failure(.invalidCharacters))
        #expect(ProfileRules.name("\u{7}\u{7}") == .failure(.invalidCharacters))
    }

    @Test("the symbols are 20, menubar.rectangle first, and nothing else is allowed (Q4)")
    func symbols() {
        #expect(ProfileSymbol.allowed.count == 20)
        #expect(Set(ProfileSymbol.allowed).count == 20)
        #expect(ProfileSymbol.allowed.first == ProfileSymbol.standard)
        #expect(ProfileSymbol.standard == "menubar.rectangle")
        #expect(ProfileSymbol.isAllowed("briefcase"))
        #expect(!ProfileSymbol.isAllowed("trash"))
    }

    @Test("a switch moves to the profile's arrangement, with a key it never held first in the zone for new items (R2)")
    func switchTarget() {
        let profile = Profile(
            name: "Work", arrangement: Arrangement(visible: [key("a")], hidden: [key("h")], alwaysHidden: [key("x")]))
        let target = ProfileTargets.switching(
            to: profile, present: [key("a"), key("h"), key("x"), key("new")], newItemZone: .hidden)
        #expect(target == Arrangement(visible: [key("a")], hidden: [key("new"), key("h")], alwaysHidden: [key("x")]))
    }

    @Test("Focus Mode keeps the listed Visible items and moves the others, in order, first into Hidden (R6.a)")
    func focusTarget() {
        let profile = Profile(
            name: "Everyday", focusAllowlist: [key("a")],
            arrangement: Arrangement(visible: [key("a"), key("b"), key("c")], hidden: [key("h")]))
        let target = ProfileTargets.focusMode(
            profile, present: [key("a"), key("b"), key("c"), key("h")], newItemZone: .hidden)
        #expect(target == Arrangement(visible: [key("a")], hidden: [key("b"), key("c"), key("h")]))
    }

    @Test("a listed key whose app does not run changes nothing (R6.c)", .tags(.negative))
    func focusAbsentKey() {
        let profile = Profile(
            name: "Everyday", focusAllowlist: [key("gone"), key("a")],
            arrangement: Arrangement(visible: [key("a"), key("b")]))
        let target = ProfileTargets.focusMode(profile, present: [key("a"), key("b")], newItemZone: .hidden)
        #expect(target == Arrangement(visible: [key("a")], hidden: [key("b")]))
    }

    @Test("Clean Setup puts every present key in Always Hidden (R7.a)")
    func cleanTarget() {
        #expect(
            ProfileTargets.cleanSetup(present: [key("a"), key("b"), key("h")])
                == Arrangement(alwaysHidden: [key("a"), key("b"), key("h")]))
    }

    @Test("a Focus turning on requests its profile and stores the active one, once (R3.a, R3.b)")
    func focusFilterOn() {
        let profiles = [id(1), id(2), id(3)]
        #expect(
            FocusFilterStep.next(filter: id(2), active: id(1), stored: nil, profiles: profiles)
                == .request(id(2), storeReturn: id(1)))
        #expect(
            FocusFilterStep.next(filter: id(3), active: id(2), stored: id(1), profiles: profiles)
                == .request(id(3), storeReturn: nil))
    }

    @Test("a Focus turning off returns to the stored profile, or the first when it was deleted (R3.d, R3.g)")
    func focusFilterOff() {
        let profiles = [id(1), id(2)]
        #expect(
            FocusFilterStep.next(filter: nil, active: id(2), stored: id(1), profiles: profiles)
                == .returnTo(id(1), firstInstead: false))
        #expect(
            FocusFilterStep.next(filter: nil, active: id(2), stored: id(9), profiles: profiles)
                == .returnTo(id(1), firstInstead: true))
    }

    @Test(
        "a deleted filter profile is not found, and an end with nothing stored does nothing (R3.e)",
        .tags(.negative))
    func focusFilterNothing() {
        #expect(FocusFilterStep.next(filter: id(9), active: id(1), stored: nil, profiles: [id(1)]) == .notFound)
        #expect(FocusFilterStep.next(filter: nil, active: id(1), stored: nil, profiles: [id(1)]) == .nothing)
        #expect(FocusFilterStep.next(filter: nil, active: nil, stored: id(9), profiles: []) == .nothing)
    }

    @Test("Copy Diagnostics' profile line holds counts and case names only (R9.b)")
    func diagnosticsLine() {
        #expect(
            ProfileDiagnostics(
                count: 3, activeLocked: true, switching: false, mode: .focusMode, focusFilterReturn: false
            )
            .line == "Profiles: 3, active locked, switching no, mode focus-mode, Focus filter return none")
        #expect(
            ProfileDiagnostics(count: 0, activeLocked: nil, switching: true, mode: .cleanSetup, focusFilterReturn: true)
                .line == "Profiles: 0, active none, switching yes, mode clean-setup, Focus filter return set")
    }
}
