import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// AppleScript rules at work (RULE-14, SPEC-FURL-2026-11-10-006): approvals, checks gated by Automation, the answer
/// remembered for each app, Allow…, the log and Copy Diagnostics, over a runner that starts nothing and Automation in
/// memory (INV4). Nothing here runs osascript or asks macOS.
@MainActor
@Suite("AppleScript rules controller")
struct AppleScriptRulesControllerTests {
    typealias Rig = RulesRig
    static let music = "com.apple.Music"
    static let tv = "com.apple.TV"
    static let playing = #"tell application "Music" to player state is playing"#

    static func trigger(
        _ script: String = playing, target: String = music, interval: Int = 300, approved: Bool = true
    ) -> RuleTrigger {
        .appleScript(
            AppleScriptCheck(
                target: target, script: script, intervalSeconds: interval,
                approval: approved ? FakeApprovals.approval(of: .appleScript(script, target: target)) : nil))
    }

    /// The log lines the controller hands over.
    final class Lines {
        var all: [String] = []
    }

    func lines(_ rig: Rig) -> Lines {
        let lines = Lines()
        rig.controller.onEvent = { lines.all.append($0.logLine) }
        return lines
    }

    @Test("Save approves a typed script for its target; the row is no longer Not approved (R1.a)")
    func saveApprovesTypedScript() async throws {
        let rig = Rig()
        await rig.controller.start(granted: [])
        let editor = RuleEditor()
        editor.name = "Music playing"
        editor.triggerKind = .appleScript
        editor.scriptTarget = Self.music
        editor.script = Self.playing
        editor.intervalMinutes = 5
        let rule = try editor.build().get()
        #expect(await rig.controller.save(rule, typedCommand: editor.commandTyped) == nil)
        #expect(rig.approvals.approves == 1)
        try #require(rig.controller.rules.count == 1)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        #expect(rig.store.rules.rules[0].trigger == Self.trigger(interval: 300))
    }

    @Test("a script with a line break is refused before the keychain is asked (R1.b)", .tags(.negative))
    func lineBreakRefused() async {
        let rig = Rig()
        let tricky = Rig.rule(1, Self.trigger("tell application \"Music\"\nplay", approved: false))
        #expect(await rig.controller.save(tricky, typedCommand: true) == .script(.hiddenCharacters))
        #expect(rig.approvals.approves == 0)
        #expect(rig.store.saves == 0)
    }

    @Test(
        "a rule another program wrote is Not approved: no check, no Automation read, one skip (R1.c)", .tags(.negative))
    func writtenByAnotherProgram() async {
        var written = Self.trigger()
        if case .appleScript(var check) = written {
            check.approval = FakeApprovals.approval(of: .shell(Self.playing))
            written = .appleScript(check)
        }
        let rig = Rig([Rig.rule(1, written)])
        await rig.controller.start(granted: [])
        await rig.settle()
        #expect(rig.runner.scripts.isEmpty)
        #expect(rig.automation.reads.isEmpty)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
        #expect(rig.outcomes == [.skipped(.notApproved)])
    }

    @Test(
        "changing only the target leaves the rule Not approved until Approve… shows the script with it (R1.e)",
        .tags(.negative))
    func targetChangeNeedsApprove() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        await rig.controller.start(granted: [])
        let editor = RuleEditor(rule: rig.controller.rules[0])
        #expect(editor.script == Self.playing && editor.scriptTarget == Self.music && editor.intervalMinutes == 5)
        editor.scriptTarget = Self.tv
        #expect(!editor.commandTyped)
        guard case .success(let edited) = editor.build() else { return }
        #expect(await rig.controller.save(edited, typedCommand: editor.commandTyped) == nil)
        #expect(rig.approvals.approves == 0)
        let id = rig.controller.rules[0].id
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
        #expect(await !rig.controller.approve(id, shown: .appleScript(Self.playing, target: Self.music)))
        #expect(rig.controller.message == .commandChanged)
        #expect(await rig.controller.approve(id, shown: .appleScript(Self.playing, target: Self.tv)))
        #expect(rig.approvals.approves == 1)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        await rig.settle { rig.automation.reads.contains(Self.tv) }
        #expect(rig.automation.reads.last == Self.tv)
    }

    @Test(
        "an allowed target's rule is checked at once and every interval, and fires on a turn to true (R2.a, R2.b)")
    func checksAndFires() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        let lines = lines(rig)
        rig.automation.answer(.granted, for: Self.music)
        rig.runner.script(.failed(1), .succeeded, .succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.scripts.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(300)])
        #expect(rig.outcomes.isEmpty)
        rig.clock.advance(by: 300)
        await rig.settle { rig.runner.scripts.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        rig.clock.advance(by: 300)
        await rig.settle { rig.runner.scripts.count == 3 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        #expect(rig.runner.scripts == Array(repeating: "\(Self.music) \(Self.playing)", count: 3))
        #expect(rig.runner.commands.isEmpty)
        #expect(
            lines.all.filter { $0.hasPrefix("AppleScript check:") } == [
                "AppleScript check: exit 1", "AppleScript check: exit 0", "AppleScript check: exit 0",
            ])
        #expect(lines.all.contains("Rule sources: applescript"))
    }

    @Test("a target that is not running runs nothing and asks nothing, and the checks go on (R3.a)", .tags(.negative))
    func notRunning() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        let lines = lines(rig)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.clock.advance(by: 300)
        await rig.settle { rig.automation.reads.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.runner.scripts.isEmpty)
        #expect(rig.automation.requests.isEmpty)
        #expect(rig.outcomes.isEmpty)
        #expect(
            lines.all.filter { $0.hasPrefix("AppleScript check:") } == [
                "AppleScript check: not run, automation not running",
                "AppleScript check: not run, automation not running",
            ])
    }

    @Test(
        "a denied target runs nothing over three checks, needs Automation and is skipped once a launch (R3.b)",
        .tags(.negative))
    func denied() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.denied, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        for count in 2...3 {
            rig.clock.advance(by: 300)
            await rig.settle { rig.automation.reads.count == count && rig.clock.sleepingUntil.count == 1 }
        }
        #expect(rig.automation.reads.count == 3)
        #expect(rig.runner.scripts.isEmpty)
        #expect(rig.automation.requests.isEmpty)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .needsAutomation)
        #expect(rig.outcomes == [.skipped(.needsAutomation)])
    }

    @Test("a rule fires again once its target quit and came back (R3.c)")
    func firesAgainAfterQuit() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.granted, for: Self.music)
        rig.runner.script(.succeeded, .succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.scripts.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.automation.answer(.notRunning, for: Self.music)
        rig.clock.advance(by: 300)
        await rig.settle { rig.automation.reads.count == 2 && rig.clock.sleepingUntil.count == 1 }
        rig.automation.answer(.granted, for: Self.music)
        rig.clock.advance(by: 300)
        await rig.settle { rig.runner.scripts.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10), .showedZone(.hidden, seconds: 10)])
    }

    @Test("a target never read since launch reads Active, with no Allow…, and is not waiting (R3.d)")
    func neverRead() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.controller.automationStates.isEmpty)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        #expect(rig.controller.diagnostics.waiting == 0)
    }

    @Test("denied, then the target quits: the rule still needs Automation and waits (R3.e)", .tags(.negative))
    func deniedThenQuit() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.denied, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.automation.answer(.notRunning, for: Self.music)
        rig.clock.advance(by: 300)
        await rig.settle { rig.automation.reads.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.controller.automationStates == [Self.music: .denied])
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .needsAutomation)
        #expect(rig.controller.diagnostics.waiting == 1)
    }

    @Test("Allow… on a running target not asked yet asks once, and the rule checks at once when allowed (R4.a)")
    func allowAsksOnce() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.notAsked, for: Self.music)
        rig.automation.answerRequests(with: .granted, for: Self.music)
        rig.runner.script(.succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .needsAutomation)
        #expect(rig.automation.requests.isEmpty)
        await rig.controller.allowAutomation(rig.controller.rules[0].id)
        #expect(rig.automation.requests == [Self.music])
        await rig.settle { rig.runner.scripts.count == 1 }
        #expect(rig.runner.scripts == ["\(Self.music) \(Self.playing)"])
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        #expect(rig.outcomes == [.skipped(.needsAutomation), .showedZone(.hidden, seconds: 10)])
    }

    @Test(
        "Allow… on a denied target asks nothing and opens Automation, also while the app is not running (R4.b)",
        .tags(.negative))
    func allowDenied() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.denied, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        let id = rig.controller.rules[0].id
        await rig.controller.allowAutomation(id)
        rig.automation.answer(.notRunning, for: Self.music)
        await rig.controller.allowAutomation(id)
        #expect(rig.automation.requests.isEmpty)
        #expect(rig.systemSettings.automationOpened == 2)
        #expect(rig.runner.scripts.isEmpty)
    }

    @Test(
        "Allow… on a target not asked yet that is not running asks nothing and says to open it first (R4.d)",
        .tags(.negative))
    func allowNotRunning() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.notAsked, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.automation.answer(.notRunning, for: Self.music)
        await rig.controller.allowAutomation(rig.controller.rules[0].id)
        #expect(rig.automation.requests.isEmpty)
        #expect(rig.systemSettings.automationOpened == 0)
        #expect(rig.controller.message == .openAppFirst(Self.music))
    }

    @Test("a second Allow… while macOS still asks asks nothing more (Idempotency)", .tags(.negative))
    func allowWhileAsking() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.notAsked, for: Self.music)
        rig.automation.holdRequests()
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        let id = rig.controller.rules[0].id
        let first = Task { await rig.controller.allowAutomation(id) }
        await rig.settle { rig.automation.requests.count == 1 }
        await rig.controller.allowAutomation(id)
        #expect(rig.automation.requests == [Self.music])
        rig.automation.releaseRequest()
        await first.value
        #expect(rig.automation.requests == [Self.music])
    }

    @Test(
        "a request that macOS answers with neither allowed nor denied says so; an unapproved rule's Allow… asks nothing (review F1)",
        .tags(.negative))
    func allowOtherAnswers() async {
        let rig = Rig([Rig.rule(1, Self.trigger()), Rig.rule(2, Self.trigger(target: Self.tv, approved: false))])
        rig.automation.answer(.notAsked, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        let id = rig.controller.rules[0].id
        for (answer, message) in [
            (AutomationState.unknown(-1712), RulesMessage.automationUnavailable(-1712)),
            (.notRunning, .openAppFirst(Self.music)), (.notAsked, .automationUnavailable(-1744)),
        ] {
            rig.automation.answer(.notAsked, for: Self.music)
            rig.automation.answerRequests(with: answer, for: Self.music)
            rig.controller.clearMessage()
            await rig.controller.allowAutomation(id)
            #expect(rig.controller.message == message, "\(answer)")
        }
        #expect(rig.automation.requests == [Self.music, Self.music, Self.music])
        let reads = rig.automation.reads.count
        await rig.controller.allowAutomation(rig.controller.rules[1].id)
        #expect(rig.automation.reads.count == reads)
        #expect(rig.automation.requests.count == 3)
    }

    @Test(
        "coming forward while a check runs its script restarts nothing, so the script runs once per interval (review F2)",
        .tags(.negative))
    func refreshDuringRun() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.granted, for: Self.music)
        rig.runner.holdScripts()
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.scripts.count == 1 }
        await rig.controller.refreshAutomation()
        await rig.settle { rig.runner.scripts.count > 1 }
        #expect(rig.runner.scripts.count == 1)
        rig.runner.releaseScripts()
        await rig.settle { !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.runner.scripts.count == 1)
        #expect(rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(300)])
    }

    @Test("coming forward reads Automation again and checks at once a rule whose target was allowed meanwhile (Q8)")
    func refreshChecksAtOnce() async {
        let rig = Rig([Rig.rule(1, Self.trigger())])
        rig.automation.answer(.denied, for: Self.music)
        rig.runner.script(.succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.automation.answer(.granted, for: Self.music)
        await rig.controller.refreshAutomation()
        await rig.settle { rig.runner.scripts.count == 1 }
        #expect(rig.runner.scripts.count == 1)
        #expect(rig.automation.requests.isEmpty)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
    }

    @Test("no log line or rule-log entry names the script or the target (R6.a, INV3)", .tags(.negative))
    func logsNoScript() async throws {
        let canaryApp = "com.example.canary4711"
        let canaryScript = "return \"canary4712\""
        let rig = Rig([Rig.rule(1, Self.trigger(canaryScript, target: canaryApp))])
        let lines = lines(rig)
        rig.automation.answer(.notAsked, for: canaryApp)
        rig.automation.answerRequests(with: .granted, for: canaryApp)
        rig.runner.script(.succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        await rig.controller.allowAutomation(rig.controller.rules[0].id)
        await rig.settle { rig.runner.scripts.count == 1 }
        let written = String(decoding: try JSONEncoder().encode(rig.logStore.log), as: UTF8.self)
        for text in lines.all + [written] {
            #expect(!text.contains("canary4711") && !text.contains("canary4712"), "\(text)")
        }
        #expect(lines.all.contains("Rule fired (applescript): showed hidden for 10 s"))
        #expect(lines.all.contains("Rule skipped (applescript): needs-automation"))
    }

    @Test("Save of a typed script logs its approval, and a keychain refusal says so (R6)")
    func approvalLines() async {
        let rig = Rig()
        let lines = lines(rig)
        await rig.controller.start(granted: [])
        #expect(await rig.controller.save(Rig.rule(1, Self.trigger(approved: false)), typedCommand: true) == nil)
        rig.approvals.fail(with: -25293)
        #expect(
            await rig.controller.save(Rig.rule(2, Self.trigger("return 1", approved: false)), typedCommand: true) == nil
        )
        #expect(lines.all.contains("Approved an AppleScript"))
        #expect(lines.all.contains("Could not approve an AppleScript: keychain -25293"))
        #expect(rig.controller.message == .approvalFailed(-25293))
    }

    @Test(
        "Copy Diagnostics counts a not approved AppleScript rule, and one whose target denied Automation as waiting (R7.a)"
    )
    func diagnostics() async {
        let rig = Rig([
            Rig.rule(1, Self.trigger(approved: false)), Rig.rule(2, Self.trigger("return true", target: Self.tv)),
        ])
        rig.automation.answer(.denied, for: Self.tv)
        await rig.controller.start(granted: [])
        await rig.settle { rig.automation.reads.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(
            rig.controller.diagnostics == RuleDiagnostics(rules: 2, enabled: 2, notApproved: 1, waiting: 1, leases: 0))
    }

    @Test("a new script for a checked rule restarts its check at once; quitting ends every check (R2, Idempotency)")
    func editAndQuit() async {
        let rig = Rig([Rig.rule(1, Self.trigger(interval: 600))])
        rig.automation.answer(.granted, for: Self.music)
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.scripts.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        let editor = RuleEditor(rule: rig.controller.rules[0])
        editor.script = "return true"
        #expect(editor.commandTyped)
        guard case .success(let edited) = editor.build() else { return }
        #expect(await rig.controller.save(edited, typedCommand: editor.commandTyped) == nil)
        await rig.settle { rig.runner.scripts.count == 2 }
        #expect(rig.runner.scripts.last == "\(Self.music) return true")
        rig.controller.stop()
        #expect(rig.runner.stops == 1)
        let reads = rig.automation.reads.count
        rig.clock.advance(by: 600)
        await rig.settle()
        #expect(rig.automation.reads.count == reads)
    }
}
