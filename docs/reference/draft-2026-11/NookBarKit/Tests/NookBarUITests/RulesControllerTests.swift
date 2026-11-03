import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("RulesController")
@MainActor
struct RulesControllerTests {
    let zoom = Rule(
        name: "Zoom", condition: .appLaunched(bundleIdentifier: "us.zoom.xos"), action: .showZone(.hidden, seconds: 30))

    @Test("a rule fires once when its app launches and leaves a line in the log")
    func firesAndLogs() {
        let fixture = Fixture(rules: [zoom])
        let rules = RulesController(services: fixture.services)
        rules.start()

        fixture.ruleEvents.send(.appLaunched("us.zoom.xos"))
        fixture.ruleEvents.send(.appLaunched("com.apple.Safari"))

        #expect(rules.log.map(\.ruleName) == ["Zoom"])
        #expect(fixture.store.ruleLog().map(\.ruleName) == ["Zoom"])
        rules.clearLog()
        #expect(rules.log.isEmpty)
        #expect(fixture.store.ruleLog().isEmpty)
        rules.stop()
    }

    @Test("disabled rules stay quiet, and saving a rule stores it and restarts the sources")
    func editing() {
        var off = zoom
        off.isEnabled = false
        let fixture = Fixture(rules: [off])
        let rules = RulesController(services: fixture.services)
        rules.start()

        fixture.ruleEvents.send(.appLaunched("us.zoom.xos"))
        #expect(rules.log.isEmpty)

        off.isEnabled = true
        rules.save(off)
        #expect(fixture.store.loadRules() == [off])
        #expect(fixture.ruleEvents.starts.count == 2)
        fixture.ruleEvents.send(.appLaunched("us.zoom.xos"))
        #expect(rules.log.count == 1)

        rules.delete(id: off.id)
        #expect(fixture.store.loadRules().isEmpty)
        rules.stop()
    }

    @Test("Bluetooth is watched only while a rule needs it, since macOS asks the user the first time")
    func bluetooth() {
        let headphones = Rule(
            name: "Headphones", condition: .bluetoothConnected(nameContains: "AirPods"),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [zoom])
        let rules = RulesController(services: fixture.services)
        rules.start()
        rules.save(headphones)
        rules.delete(id: headphones.id)

        #expect(fixture.ruleEvents.starts == [false, true, false])
        rules.stop()
    }

    @Test("an approved script rule runs its command and fires when it succeeds")
    func scripts() async throws {
        let command = "ping -c1 example.com"
        let check = Rule(
            name: "Online",
            condition: .script(
                ScriptCheck(command: command, interval: 60, approval: FakeApprovals.signature(of: command))),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [check])
        let rules = RulesController(services: fixture.services)
        rules.start()

        try await waitUntil { !rules.log.isEmpty }

        #expect(fixture.scripts.runs == [command])
        #expect(rules.log.map(\.ruleName) == ["Online"])
        #expect(rules.unapproved.isEmpty)
        rules.stop()
    }

    @Test("a command Furl did not approve, or one changed after approval, never runs and is logged once")
    func unapprovedScripts() async throws {
        let written = Rule(
            name: "Written elsewhere", condition: .script(ScriptCheck(command: "echo written", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let changed = Rule(
            name: "Changed",
            condition: .script(
                ScriptCheck(command: "echo changed", interval: 60, approval: FakeApprovals.signature(of: "echo"))),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [written, changed])
        let rules = RulesController(services: fixture.services)
        rules.start()

        try await waitUntil { rules.unapproved.count == 2 }

        #expect(rules.unapproved == [written.id, changed.id])
        #expect(fixture.scripts.runs.isEmpty)
        #expect(rules.log.map(\.ruleName).sorted() == ["Changed", "Written elsewhere"])
        #expect(rules.log.allSatisfy { $0.detail == Texts.commandNotApproved })

        // Any rule change checks again, without a second line in the log.
        rules.save(
            Rule(name: "Other", condition: .powerAdapter(connected: true), action: .showZone(.hidden, seconds: 5)))
        try await Task.sleep(for: .milliseconds(50))
        #expect(rules.log.count == 2)
        #expect(fixture.scripts.runs.isEmpty)
        rules.stop()
    }

    @Test("approving in the sheet approves the command shown there, and the rule then runs")
    func sheetApproves() async throws {
        let command = "pgrep -x zoom.us"
        let written = Rule(
            name: "Zoom running", condition: .script(ScriptCheck(command: command, interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [written])
        let rules = RulesController(services: fixture.services)
        rules.start()
        try await waitUntil { rules.unapproved.contains(written.id) }

        await rules.approve(written)
        try await waitUntil { !fixture.scripts.runs.isEmpty }

        #expect(fixture.approvals.approved == [command])
        #expect(rules.unapproved.isEmpty)
        #expect(fixture.scripts.runs == [command])
        let saved = fixture.store.loadRules().first?.condition
        #expect(
            saved
                == .script(ScriptCheck(command: command, interval: 60, approval: FakeApprovals.signature(of: command))))
        rules.stop()
    }

    @Test("the editor approves a command the user typed or one approved already, never one only renamed")
    func editorApprovesTypedCommands() async throws {
        var written = Rule(
            name: "Written elsewhere", condition: .script(ScriptCheck(command: "echo written", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [written])
        let rules = RulesController(services: fixture.services)

        written.name = "Renamed"
        await rules.saveEdited(written)
        #expect(fixture.approvals.approved.isEmpty)
        #expect(fixture.store.loadRules() == [written])

        written.condition = .script(ScriptCheck(command: "pgrep -x Safari", interval: 60))
        await rules.saveEdited(written)
        #expect(fixture.approvals.approved == ["pgrep -x Safari"])

        written.condition = .script(
            ScriptCheck(
                command: "pgrep -x Safari", interval: 600, approval: FakeApprovals.signature(of: "pgrep -x Safari")))
        await rules.saveEdited(written)
        #expect(fixture.approvals.approved == ["pgrep -x Safari", "pgrep -x Safari"])
        #expect(fixture.store.loadRules().first?.condition == written.condition)
    }

    @Test("a command another program wrote with spaces or a newline around it still needs the Approve sheet")
    func paddedCommandsAreNotTyped() async {
        var padded = Rule(
            name: "Padded", condition: .script(ScriptCheck(command: "  echo padded\n", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [padded])
        let rules = RulesController(services: fixture.services)

        // What the editor gives back after a rename: the same command, trimmed.
        padded.name = "Renamed"
        padded.condition = .script(ScriptCheck(command: "echo padded", interval: 60))
        await rules.saveEdited(padded)

        #expect(fixture.approvals.approved.isEmpty)
        #expect(fixture.store.loadRules() == [padded])
    }

    @Test("a command with hidden or control characters is never approved, in the sheet or the editor")
    func hiddenCharacters() async {
        let fixture = Fixture()
        let model = FurlModel(services: fixture.services) { _ in FakeMenuBar() }
        let disguised = Rule(
            name: "Disguised", condition: .script(ScriptCheck(command: "echo safe\u{202E}gnp.cod", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let twoLines = Rule(
            name: "Two lines", condition: .script(ScriptCheck(command: "true\necho second", interval: 60)),
            action: .showZone(.hidden, seconds: 10))

        await model.rules.approve(disguised)
        await model.rules.saveEdited(twoLines)

        #expect(fixture.approvals.approved.isEmpty)
        #expect(model.notice == Texts.commandCannotBeApproved)
        #expect(fixture.store.loadRules() == [disguised, twoLines])
    }

    @Test("turning a rule on or off approves nothing")
    func togglingApprovesNothing() async throws {
        var written = Rule(
            name: "Written elsewhere", isEnabled: false,
            condition: .script(ScriptCheck(command: "echo written", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        let fixture = Fixture(rules: [written])
        let rules = RulesController(services: fixture.services)
        rules.start()

        try await waitUntil { rules.unapproved.contains(written.id) }
        #expect(rules.log.isEmpty)

        written.isEnabled = true
        rules.save(written)
        try await waitUntil { !rules.log.isEmpty }

        #expect(fixture.approvals.approved.isEmpty)
        #expect(fixture.scripts.runs.isEmpty)
        #expect(rules.unapproved == [written.id])
        #expect(rules.log.map(\.detail) == [Texts.commandNotApproved])
        rules.stop()
    }

    @Test("when the keychain gives no approval, the rule is kept unapproved and the user is told")
    func approvalFails() async throws {
        let fixture = Fixture()
        fixture.approvals.failApprovals()
        let model = FurlModel(services: fixture.services) { _ in FakeMenuBar() }
        let rule = Rule(
            name: "Zoom running", condition: .script(ScriptCheck(command: "pgrep -x zoom.us", interval: 60)),
            action: .showZone(.hidden, seconds: 10))

        await model.rules.saveEdited(rule)

        #expect(model.notice == Texts.cannotApproveCommand)
        #expect(fixture.store.loadRules() == [rule])
        #expect(fixture.scripts.runs.isEmpty)
    }

    @Test("a rule deleted while macOS asks about the keychain does not come back")
    func deletedWhileApproving() async throws {
        let fixture = Fixture()
        let rules = RulesController(services: fixture.services)
        let rule = Rule(
            name: "Zoom running", condition: .script(ScriptCheck(command: "pgrep -x zoom.us", interval: 60)),
            action: .showZone(.hidden, seconds: 10))
        rules.save(rule)

        fixture.approvals.holdNextApproval()
        let saving = Task { await rules.approve(rule) }
        try await waitUntil { fixture.approvals.isHeld }
        #expect(fixture.approvals.isHeld)
        rules.delete(id: rule.id)
        fixture.approvals.releaseApproval()
        await saving.value

        #expect(rules.rules.isEmpty)
        #expect(fixture.store.loadRules().isEmpty)
    }

    /// Waits up to half a second for `condition`, checking every 10 ms.
    private func waitUntil(_ condition: () -> Bool) async throws {
        var waits = 0
        while !condition(), waits < 50 {
            try await Task.sleep(for: .milliseconds(10))
            waits += 1
        }
    }
}
