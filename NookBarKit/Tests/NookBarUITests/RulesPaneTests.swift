import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What Settings › Rules says and what its editor builds (R1, R4, R7, R8, R10 of slice 9).
@MainActor
@Suite("Rules pane")
struct RulesPaneTests {
    @Test("the editor opens a rule's fields and builds the same rule back")
    func editorRoundTrip() throws {
        let rules: [Rule] = [
            RulesRig.rule(1, .appQuit(bundleIdentifier: "com.apple.finder"), .showZone(.alwaysHidden, seconds: 30)),
            RulesRig.rule(2, .batteryBelow(percent: 25)),
            RulesRig.rule(3, .powerAdapter(connected: false)),
            RulesRig.rule(4, .wifiJoined(networkName: "Office")),
            RulesRig.rule(5, .bluetoothConnected(nameContains: nil)),
            RulesRig.rule(
                6, .timeWindow(TimeWindow(startMinute: 540, endMinute: 1020, weekdays: [2, 6])),
                .showZone(.hidden, seconds: nil)),
            RulesRig.rule(
                7, .shellCommand(ShellCheck(command: "true", intervalSeconds: 300, approval: Data([1]))),
                .showItem(ItemKey(text: "com.example.a")!, seconds: 20)),
            RulesRig.rule(8, .appActivated(bundleIdentifier: "com.apple.Safari"), .switchProfile(UUID())),
        ]
        for rule in rules {
            let editor = RuleEditor(rule: rule)
            #expect(!editor.isNew)
            #expect(try editor.build().get() == rule, "\(rule.name)")
            #expect(!editor.commandTyped)
        }
    }

    @Test(
        "the editor opens an AppleScript rule's fields and builds it back; only a changed script is typed (R1 of SPEC-FURL-2026-11-10-006)"
    )
    func appleScriptEditor() throws {
        let rule = RulesRig.rule(
            1,
            .appleScript(
                AppleScriptCheck(
                    target: "com.apple.Music", script: "return true", intervalSeconds: 600, approval: Data([7]))))
        let editor = RuleEditor(rule: rule)
        #expect(editor.triggerKind == .appleScript)
        #expect(editor.scriptTarget == "com.apple.Music" && editor.script == "return true")
        #expect(editor.intervalMinutes == 10)
        #expect(!editor.commandTyped)
        #expect(try editor.build().get() == rule)
        // The approval covers the script with its app: another app drops it, and is not a typed script (R1.e).
        editor.scriptTarget = "com.apple.TV"
        #expect(!editor.commandTyped)
        #expect(
            editor.trigger
                == .appleScript(AppleScriptCheck(target: "com.apple.TV", script: "return true", intervalSeconds: 600)))
        editor.script = "return false"
        #expect(editor.commandTyped)
        editor.script = "return true"
        #expect(!editor.commandTyped)
    }

    @Test("a command typed in the editor is marked typed and loses the approval it had (R4, ADR-FURL-2026-10-22-006)")
    func typedCommand() throws {
        let rule = RulesRig.rule(
            1, .shellCommand(ShellCheck(command: "true", intervalSeconds: 60, approval: Data([1, 2]))))
        let editor = RuleEditor(rule: rule)
        editor.command = "false"
        #expect(editor.commandTyped)
        let built = try editor.build().get()
        #expect(built.trigger == .shellCommand(ShellCheck(command: "false", intervalSeconds: 60)))
    }

    @Test(
        "a command changed and changed back is not typed, so Save does not approve it (review F2)",
        .tags(.negative))
    func typedAndBack() async {
        let rule = RulesRig.rule(1, .shellCommand(ShellCheck(command: "true", intervalSeconds: 60)))
        let editor = RuleEditor(rule: rule)
        editor.command = "true x"
        editor.command = "true"
        #expect(!editor.commandTyped)
        let rig = RulesRig([rule])
        await rig.controller.start(granted: [])
        guard case .success(let built) = editor.build() else { return }
        #expect(await rig.controller.save(built, typedCommand: editor.commandTyped) == nil)
        #expect(rig.approvals.approves == 0)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
    }

    @Test("Show item without an item and Switch profile without a profile are refused (R1.c)", .tags(.negative))
    func missingChoices() {
        let editor = RuleEditor()
        editor.name = "Show"
        editor.actionKind = .showItem
        #expect(throws: RuleEditError.missingItem) { try editor.build().get() }
        editor.actionKind = .switchProfile
        #expect(throws: RuleEditError.missingProfile) { try editor.build().get() }
        #expect(editor.isNew)
    }

    @Test("every state, outcome, refusal and link has words of its own (R1, R8.a, R10)")
    func words() {
        let states: [RuleStatus] = [
            .active, .off, .notApproved, .needs(.location), .needs(.bluetooth), .noBattery, .waitingForStableName,
            .profileNotFound, .unsupported, .needsAutomation,
        ]
        #expect(Set(states.map(\.text)).count == states.count)
        let outcomes: [RuleOutcome] =
            [
                .showedZone(.hidden, seconds: 10), .showedZone(.alwaysHidden, seconds: nil), .showedItem(seconds: 5),
                .switchedProfile,
            ]
            + RuleSkip.allCases.map(RuleOutcome.skipped) + RuleFailure.allCases.map(RuleOutcome.failed)
        #expect(Set(outcomes.map(\.text)).count == outcomes.count)
        #expect(RuleOutcome.showedZone(.hidden, seconds: 10).text == "Showed Hidden for 10 s")
        let errors: [RuleEditError] = [
            .name(.empty), .name(.tooLong), .name(.invalidCharacters), .missingApp, .invalidNetwork, .missingDevice,
            .sameStartAndEnd, .command(.empty), .command(.tooLong), .command(.hiddenCharacters), .missingProfile,
            .missingItem, .limitReached, .script(.empty), .script(.tooLong), .script(.hiddenCharacters),
        ]
        #expect(Set(errors.map(\.text)).count == errors.count)
        let work = UUID()
        let titles = Command.listed(profiles: [work]).map { $0.linkTitle(profiles: [(work, "Work")]) }
        #expect(Set(titles).count == titles.count)
        #expect(titles.last == "Switch to Work")
    }

    @Test("a rule's event and action read with the names the user gave")
    func summaries() {
        #expect(RuleTrigger.wifiJoined(networkName: "Office").text == "When this Mac joins “Office”")
        #expect(RuleTrigger.batteryBelow(percent: 20).text == "When the battery falls below 20 %")
        let profile = UUID()
        #expect(RuleAction.switchProfile(profile).text(profiles: [(profile, "Work")], items: []) == "Switch to Work")
        #expect(
            RuleAction.showZone(.hidden, seconds: nil).text(profiles: [], items: [])
                == "Show Hidden until the window ends")
    }

    @Test("SPEC-003 R3: RuleEditor supports all 5 new triggers and enforces supportsRevert")
    func newTriggersAndSupportsRevertInEditor() throws {
        let studio = try #require(DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let rules: [Rule] = [
            Rule(
                id: RulesRig.id(11), name: "Offline", revertsWhenEnded: true,
                trigger: .wifiDisconnected, action: .showZone(.hidden, seconds: 10)),
            Rule(
                id: RulesRig.id(12), name: "Away", revertsWhenEnded: true,
                trigger: .wifiNotMatching(networkName: "Home"), action: .showZone(.hidden, seconds: 10)),
            Rule(
                id: RulesRig.id(13), name: "BTDrop", revertsWhenEnded: false,
                trigger: .bluetoothDisconnected(nameContains: "AirPods"), action: .showZone(.hidden, seconds: 10)),
            Rule(
                id: RulesRig.id(14), name: "Display", revertsWhenEnded: true,
                trigger: .displayConnected(display: studio, name: "Studio Display"),
                action: .showZone(.hidden, seconds: 10)),
            Rule(
                id: RulesRig.id(15), name: "Dark", revertsWhenEnded: true,
                trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10)),
        ]
        for rule in rules {
            let editor = RuleEditor(rule: rule)
            #expect(try editor.build().get() == rule)
        }

        // Instantaneous triggers report supportsRevert == false and build revertsWhenEnded == false.
        let editor = RuleEditor()
        editor.name = "Instant"
        editor.revertsWhenEnded = true
        editor.triggerKind = .appQuit
        editor.bundleIdentifier = "com.apple.Terminal"
        #expect(!editor.supportsRevert)
        #expect(try !editor.build().get().revertsWhenEnded)

        // Display trigger without choosing a display fails with missingDisplay.
        editor.triggerKind = .displayConnected
        editor.selectedDisplay = nil
        #expect(throws: RuleEditError.missingDisplay) { try editor.build().get() }
    }

    @Test("selectApplication sets trimmed bundle identifier and auto-fills empty rule name without losing manual name")
    func selectApplicationFillsBundleAndName() throws {
        let editor = RuleEditor()
        editor.triggerKind = .appActivated
        editor.selectApplication(name: "Xcode", bundle: "com.apple.dt.Xcode")
        #expect(editor.bundleIdentifier == "com.apple.dt.Xcode")
        #expect(editor.name == "Xcode")
        let built = try editor.build().get()
        let checked = try RuleEditCheck.checked(built, profiles: []).get()
        #expect(checked.trigger == .appActivated(bundleIdentifier: "com.apple.dt.Xcode"))

        // If user already typed a custom rule name, choosing another app keeps the custom name.
        editor.name = "Focus Coding"
        editor.selectApplication(name: "Simulator", bundle: "com.apple.iphonesimulator")
        #expect(editor.bundleIdentifier == "com.apple.iphonesimulator")
        #expect(editor.name == "Focus Coding")
    }
}
