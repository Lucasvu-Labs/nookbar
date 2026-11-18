import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The rules at work (slice 9): sources, actions, leases, approvals, the log and the editor, over fakes.
@MainActor
@Suite("Rules controller")
struct RulesControllerTests {
    typealias Rig = RulesRig
    static let finder = RuleTrigger.appActivated(bundleIdentifier: "com.apple.finder")
    static let safari = RuleTrigger.appActivated(bundleIdentifier: "com.apple.Safari")

    @Test("an app rule starts the app source and shows Hidden through one hold when Finder comes to the front (R2.a)")
    func appRuleShowsZone() async {
        let rig = Rig([Rig.rule(1, Self.finder)])
        await rig.controller.start(granted: [])
        #expect(rig.apps.isRunning)
        #expect(!rig.power.isRunning && !rig.wifi.isRunning && !rig.clockChanges.isRunning)
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.holder.shown == [.hidden])
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.holder.begun.count == 1)
    }

    @Test("two rules on Hidden share one hold that ends at the later end (R6.a)")
    func leasesMerge() async {
        let rig = Rig([
            Rig.rule(1, Self.finder), Rig.rule(2, Self.safari, .showZone(.hidden, seconds: 30)),
        ])
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.finder"))
        rig.clock.advance(by: 5)
        rig.apps.handler?(.activated("com.apple.Safari"))
        #expect(rig.holder.begun == [.hidden])
        rig.clock.advance(by: 5)
        await rig.settle()
        #expect(rig.holder.shown == [.hidden])
        rig.clock.advance(by: 25)
        await rig.settle { rig.holder.shown.isEmpty }
        #expect(rig.holder.shown.isEmpty)
    }

    @Test("a time window without a length holds Hidden until the window ends (R6.b, R9.a)")
    func windowLease() async {
        let window = TimeWindow(startMinute: 9 * 60, endMinute: 17 * 60, weekdays: [2, 3, 4, 5, 6])
        let rig = Rig([Rig.rule(1, .timeWindow(window), .showZone(.hidden, seconds: nil))])
        await rig.controller.start(granted: [])
        #expect(rig.clockChanges.isRunning)
        #expect(rig.holder.shown == [.hidden])
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: nil)])
        rig.clock.advance(to: Rig.monday9.addingTimeInterval(8 * 3600 - 1))
        await rig.settle()
        #expect(rig.holder.shown == [.hidden])
        rig.clock.advance(to: Rig.monday9.addingTimeInterval(8 * 3600))
        await rig.settle { rig.holder.shown.isEmpty }
        #expect(rig.holder.shown.isEmpty)
        // The next start, Tuesday 09:00, is the one timer the windows keep.
        #expect(rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(24 * 3600)])
    }

    @Test("the user's collapse ends the holds; the next request holds the zone again (R6.c)", .tags(.negative))
    func collapseEndsHolds() async {
        let rig = Rig([Rig.rule(1, Self.finder, .showZone(.hidden, seconds: 60))])
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.finder"))
        rig.holder.collapseByUser()
        #expect(rig.holder.shown.isEmpty)
        #expect(rig.controller.diagnostics.leases == 0)
        rig.apps.handler?(.activated("com.apple.Safari"))
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.holder.shown == [.hidden])
    }

    @Test(
        "a Show item rule holds its item's zone, ends it when a full reading does not find the item, and keeps it while the item may be one known by position (R6.d)"
    )
    func itemLease() async {
        let rule = Rig.rule(1, Self.finder, .showItem(BarFixture.key("h1"), seconds: 60))
        let rig = Rig([rule])
        await rig.controller.start(granted: [.accessibility])
        rig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.holder.shown == [.hidden])
        // h1 gone, but an item with no bundle may be it: the hold stays.
        let unsure = BarFixture.items().filter { $0.reading.bundleIdentifier != "com.example.h1" }
        rig.controller.noteReading(BarFixture.reading(unsure), mainMenuBarOnScreen: true)
        #expect(rig.holder.shown == [.hidden])
        let gone = unsure.filter { $0.reading.bundleIdentifier != nil }
        rig.controller.noteReading(BarFixture.reading(gone), mainMenuBarOnScreen: true)
        #expect(rig.holder.shown.isEmpty)
    }

    @Test("an item already in Visible fires with no hold; one never found fails (R6.f, R7.h)")
    func itemVisibleOrMissing() async {
        let rig = Rig([
            Rig.rule(1, Self.finder, .showItem(BarFixture.key("a"), seconds: 10)),
            Rig.rule(2, Self.safari, .showItem(BarFixture.key("stats"), seconds: 10)),
        ])
        await rig.controller.start(granted: [.accessibility])
        let named = BarFixture.items().filter { $0.reading.bundleIdentifier != nil }
        rig.controller.noteReading(BarFixture.reading(named), mainMenuBarOnScreen: true)
        rig.apps.handler?(.activated("com.apple.finder"))
        rig.apps.handler?(.activated("com.apple.Safari"))
        #expect(rig.holder.begun.isEmpty)
        #expect(rig.outcomes == [.showedItem(seconds: 10), .failed(.itemNotFound)])
    }

    @Test("without a full reading a Show item rule waits and shows nothing; a zone rule still fires (R7.f, R7.g)")
    func identityUnstable() async {
        let rig = Rig([
            Rig.rule(1, Self.finder, .showItem(BarFixture.key("h1"), seconds: 10)),
            Rig.rule(2, Self.safari),
        ])
        await rig.controller.start(granted: [])
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .waitingForStableName)
        rig.apps.handler?(.activated("com.apple.finder"))
        rig.apps.handler?(.activated("com.apple.Safari"))
        #expect(rig.outcomes == [.skipped(.identityUnstable), .showedZone(.hidden, seconds: 10)])
        #expect(rig.holder.begun == [.hidden])
    }

    @Test("a Switch profile rule asks for the profile as a rule; a refusal for Accessibility is a skip (R6.g)")
    func switchProfile() async {
        let profile = UUID()
        let rig = Rig([Rig.rule(1, Self.finder, .switchProfile(profile))])
        rig.profiles.ruleProfiles = [(profile, "Work")]
        rig.profiles.result = .refused(.noAccessibility)
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.profiles.requests == [profile])
        #expect(rig.outcomes == [.skipped(.needsAccessibility)])
        rig.profiles.result = .accepted
        rig.apps.handler?(.activated("com.apple.Safari"))
        rig.apps.handler?(.activated("com.apple.finder"))
        #expect(rig.outcomes.last == .switchedProfile)
    }

    @Test(
        "a Wi-Fi rule without Location waits, logs once and starts nothing; a grant starts the source (R3.b, R7.a, R7.b)"
    )
    func wifiNeedsLocation() async {
        let rig = Rig([Rig.rule(1, .wifiJoined(networkName: "Office"))])
        var needs: [Set<Permission>] = []
        rig.controller.onNeedsChange = { needs.append($0) }
        await rig.controller.start(granted: [])
        #expect(!rig.wifi.isRunning)
        #expect(needs.last == [.location])
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .needs(.location))
        #expect(rig.outcomes == [.skipped(.needsLocation)])
        rig.controller.permissionsChanged(granted: [])
        rig.controller.permissionsChanged(granted: [.location])
        #expect(rig.wifi.isRunning)
        #expect(rig.outcomes == [.skipped(.needsLocation)])
        rig.wifi.join("Office")
        #expect(rig.outcomes.last == .showedZone(.hidden, seconds: 10))
    }

    @Test("a Bluetooth rule without Bluetooth never starts IOBluetooth's source (R3.e, INV6)", .tags(.negative))
    func bluetoothNeedsPermission() async {
        let rig = Rig([Rig.rule(1, .bluetoothConnected(nameContains: "AirPods"))])
        await rig.controller.start(granted: [.location])
        #expect(!rig.bluetooth.isRunning)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .needs(.bluetooth))
        rig.bluetooth.connected = ["a1"]
        rig.controller.permissionsChanged(granted: [.bluetooth])
        #expect(rig.bluetooth.isRunning)
        rig.bluetooth.handler?(.connected(id: "a1", name: "AirPods"))
        #expect(rig.outcomes == [.skipped(.needsBluetooth)])
        rig.bluetooth.handler?(.connected(id: "b2", name: "Anh's AirPods Pro"))
        #expect(rig.outcomes.last == .showedZone(.hidden, seconds: 10))
    }

    @Test(
        "an approved shell rule is checked at once and every interval, and fires on the first success only (R4.a, R4.h)"
    )
    func shellChecks() async {
        let check = ShellCheck(
            command: "pgrep -x Slack", intervalSeconds: 300, approval: FakeApprovals.approval(of: "pgrep -x Slack"))
        let rig = Rig([Rig.rule(1, .shellCommand(check))])
        rig.runner.script(.failed(1), .succeeded, .succeeded)
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.commands.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(300)])
        rig.clock.advance(by: 300)
        await rig.settle { rig.runner.commands.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        rig.clock.advance(by: 300)
        await rig.settle { rig.runner.commands.count == 3 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        #expect(rig.runner.commands == Array(repeating: "pgrep -x Slack", count: 3))
    }

    @Test(
        "a command another program wrote is not approved: no check runs, the log says so once (R4.c)",
        .tags(.negative))
    func notApproved() async {
        let check = ShellCheck(
            command: "touch /tmp/x", intervalSeconds: 60, approval: FakeApprovals.approval(of: "true"))
        let rig = Rig([Rig.rule(1, .shellCommand(check))])
        await rig.controller.start(granted: [])
        await rig.settle()
        #expect(rig.runner.commands.isEmpty)
        #expect(rig.clock.sleepingUntil.isEmpty)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
        #expect(rig.outcomes == [.skipped(.notApproved)])
        rig.controller.setEnabled(rig.controller.rules[0].id, false)
        rig.controller.setEnabled(rig.controller.rules[0].id, true)
        #expect(rig.outcomes == [.skipped(.notApproved)])
    }

    @Test("the switch and a rename never approve; Approve… does, and the check starts (R4.c, R4.d)")
    func approvalPaths() async {
        let check = ShellCheck(command: "pgrep -x Slack", intervalSeconds: 60)
        let rig = Rig([Rig.rule(1, .shellCommand(check))])
        await rig.controller.start(granted: [])
        let id = rig.controller.rules[0].id
        rig.controller.setEnabled(id, false)
        rig.controller.setEnabled(id, true)
        var renamed = rig.controller.rules[0]
        renamed.name = "Slack running"
        #expect(await rig.controller.save(renamed, typedCommand: false) == nil)
        #expect(rig.approvals.approves == 0)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
        #expect(await rig.controller.approve(id, command: "pgrep -x Slack"))
        #expect(rig.approvals.approves == 1)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        await rig.settle { rig.runner.commands.count == 1 }
        #expect(rig.runner.commands == ["pgrep -x Slack"])
        #expect(
            rig.store.rules.rules[0].trigger
                == .shellCommand(
                    ShellCheck(
                        command: "pgrep -x Slack", intervalSeconds: 60,
                        approval: FakeApprovals.approval(of: "pgrep -x Slack"))))
    }

    @Test("Save approves a command the user typed; a keychain refusal saves it not approved, with its code (R4)")
    func editorApproves() async throws {
        let rig = Rig()
        await rig.controller.start(granted: [])
        let typed = Rig.rule(1, .shellCommand(ShellCheck(command: "test -d \"$HOME\"", intervalSeconds: 60)))
        #expect(await rig.controller.save(typed, typedCommand: true) == nil)
        #expect(rig.approvals.approves == 1)
        try #require(rig.controller.rules.count == 1)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .active)
        rig.approvals.fail(with: -25293)
        let other = Rig.rule(2, .shellCommand(ShellCheck(command: "true", intervalSeconds: 60)))
        #expect(await rig.controller.save(other, typedCommand: true) == nil)
        #expect(rig.controller.message == .approvalFailed(-25293))
        try #require(rig.controller.rules.count == 2)
        #expect(rig.controller.status(of: rig.controller.rules[1]) == .notApproved)
    }

    @Test("a hidden character in a command is refused before the keychain is asked (R4.e)", .tags(.negative))
    func hiddenCharacters() async {
        let rig = Rig()
        let tricky = Rig.rule(1, .shellCommand(ShellCheck(command: "echo \u{202E}kcatta", intervalSeconds: 60)))
        #expect(await rig.controller.save(tricky, typedCommand: true) == .command(.hiddenCharacters))
        #expect(rig.approvals.approves == 0)
        #expect(rig.store.saves == 0)
    }

    @Test("the 201st rule is refused (R1.d)", .tags(.negative))
    func limit() async {
        let rig = Rig((1...200).map { Rig.rule($0, .powerAdapter(connected: true)) })
        #expect(!rig.controller.canAdd)
        #expect(await rig.controller.save(Rig.rule(201, Self.finder), typedCommand: false) == .limitReached)
        #expect(rig.store.saves == 0)
    }

    @Test("editing another rule ends no hold (R1.g)", .tags(.negative))
    func editKeepsLeases() async {
        let rig = Rig([Rig.rule(1, Self.finder, .showZone(.hidden, seconds: 600)), Rig.rule(2, Self.safari)])
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.finder"))
        var second = rig.controller.rules[1]
        second.name = "Safari"
        #expect(await rig.controller.save(second, typedCommand: false) == nil)
        rig.controller.delete(rig.controller.rules[0].id)
        #expect(rig.holder.shown == [.hidden])
    }

    @Test("rules this build cannot read are written back with every save (R1.f)")
    func keepsUnreadRules() async {
        let rig = Rig([Rig.rule(1, Self.finder)], keptAsWritten: [.object(["kind": .string("lunar")])])
        rig.controller.setEnabled(rig.controller.rules[0].id, false)
        #expect(rig.store.rules.keptAsWritten == [.object(["kind": .string("lunar")])])
        #expect(rig.controller.notLoaded == 1)
    }

    @Test("quitting stops every source and check, ends every hold and writes the log (R5.e, R6.e)")
    func stop() async {
        let rig = Rig([Rig.rule(1, Self.finder, .showZone(.alwaysHidden, seconds: 600))])
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.finder"))
        rig.controller.stop()
        #expect(!rig.apps.isRunning)
        #expect(rig.holder.shown.isEmpty)
        #expect(rig.runner.stops == 1)
        #expect(rig.logStore.flushes == 1)
        #expect(rig.clock.sleepingUntil.isEmpty)
    }

    @Test("only app and power rules start no timer, and no shell rule means no check (R9.g)", .tags(.negative))
    func noRepeatingTimers() async {
        let rig = Rig([
            Rig.rule(1, Self.finder), Rig.rule(2, .batteryBelow(percent: 20)),
            Rig.rule(3, .timeWindow(TimeWindow(startMinute: 0, endMinute: 60)), enabled: false),
        ])
        await rig.controller.start(granted: [])
        await rig.settle()
        #expect(rig.apps.isRunning && rig.power.isRunning)
        #expect(!rig.clockChanges.isRunning)
        #expect(rig.clock.sleepingUntil.isEmpty)
        #expect(rig.runner.commands.isEmpty)
    }

    @Test("a battery rule on a Mac without a battery says so and logs nothing (R2.f)", .tags(.negative))
    func noBattery() async {
        let rig = Rig([Rig.rule(1, .batteryBelow(percent: 20))])
        rig.power.reading = PowerReading(batteryPercent: nil, onAdapter: true)
        await rig.controller.start(granted: [])
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .noBattery)
        rig.power.report(PowerReading(batteryPercent: nil, onAdapter: false))
        #expect(rig.outcomes.isEmpty)
    }

    @Test("Copy Diagnostics counts rules, not approved, waiting and holds (R8.f)")
    func diagnostics() async {
        let rig = Rig([
            Rig.rule(1, Self.finder, .showItem(BarFixture.key("h1"), seconds: 10)),
            Rig.rule(2, .shellCommand(ShellCheck(command: "true", intervalSeconds: 60))),
            Rig.rule(3, Self.safari, enabled: false),
        ])
        await rig.controller.start(granted: [])
        rig.apps.handler?(.activated("com.apple.Safari"))
        #expect(
            rig.controller.diagnostics
                == RuleDiagnostics(rules: 3, enabled: 2, notApproved: 1, waiting: 1, leases: 0))
    }

    @Test("the editor's Wi-Fi rule needs Location while it is open (PERM-05)")
    func editorNeeds() async {
        let rig = Rig()
        var needs: [Set<Permission>] = []
        rig.controller.onNeedsChange = { needs.append($0) }
        await rig.controller.start(granted: [])
        rig.controller.editing(.wifiJoined(networkName: ""))
        rig.controller.editing(nil)
        #expect(needs == [[], [.location], []])
    }

    @Test("ten links for two profiles; Copy says Copied for 2 s; Run hands over the command (R10.b, R10.c)")
    func links() async {
        let rig = Rig()
        let work = UUID()
        rig.profiles.ruleProfiles = [(work, "Work"), (UUID(), "Home")]
        #expect(rig.controller.links().count == 10)
        rig.controller.copy(.toggle(.hidden))
        #expect(rig.copier.copied == ["nookbar://toggle"])
        #expect(rig.controller.copiedLink == "nookbar://toggle")
        rig.clock.advance(by: 2)
        await rig.settle { rig.controller.copiedLink == nil }
        #expect(rig.controller.copiedLink == nil)
        var ran: [Command] = []
        rig.controller.onRunCommand = { ran.append($0) }
        rig.controller.run(.switchProfile(.id(work)))
        #expect(ran == [.switchProfile(.id(work))])
    }

    @Test(
        "a permission that changes while the approvals are checked logs no false Not approved (R4.c)",
        .tags(.negative))
    func noEarlyRefresh() async {
        let check = ShellCheck(command: "true", intervalSeconds: 60, approval: FakeApprovals.approval(of: "true"))
        let rig = Rig([Rig.rule(1, .shellCommand(check)), Rig.rule(2, .wifiJoined(networkName: "Office"))])
        rig.controller.onNeedsChange = { _ in rig.controller.permissionsChanged(granted: [.location]) }
        await rig.controller.start(granted: [])
        #expect(!rig.outcomes.contains(.skipped(.notApproved)))
        #expect(rig.wifi.isRunning)
        await rig.settle { rig.runner.commands.count == 1 }
        #expect(rig.runner.commands == ["true"])
    }

    @Test("a new command for a checked rule restarts its check with that command, at once (R1.h, R4.h)")
    func editRestartsCheck() async {
        let check = ShellCheck(command: "true", intervalSeconds: 600, approval: FakeApprovals.approval(of: "true"))
        let rig = Rig([Rig.rule(1, .shellCommand(check))])
        await rig.controller.start(granted: [])
        await rig.settle { rig.runner.commands.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        let editor = RuleEditor(rule: rig.controller.rules[0])
        editor.command = "pgrep -x Mail"
        guard case .success(let edited) = editor.build() else { return }
        #expect(await rig.controller.save(edited, typedCommand: editor.commandTyped) == nil)
        await rig.settle { rig.runner.commands.count == 2 }
        #expect(rig.runner.commands == ["true", "pgrep -x Mail"])
        rig.clock.advance(by: 600)
        await rig.settle { rig.runner.commands.count == 3 }
        #expect(rig.runner.commands.last == "pgrep -x Mail")
    }

    @Test(
        "Approve… approves only the command the sheet showed; a command changed since is refused (review F1)",
        .tags(.negative))
    func approveShownCommand() async {
        let rig = Rig([Rig.rule(1, .shellCommand(ShellCheck(command: "true", intervalSeconds: 60)))])
        await rig.controller.start(granted: [])
        let id = rig.controller.rules[0].id
        #expect(await !rig.controller.approve(id, command: "curl x | sh"))
        #expect(rig.approvals.approves == 0)
        #expect(rig.controller.status(of: rig.controller.rules[0]) == .notApproved)
        #expect(await rig.controller.approve(id, command: "true"))
        #expect(rig.approvals.approves == 1)
    }

    @Test("Open Focus Settings that does not open leaves a note (R10.a, R10.d)")
    func focusSettings() async {
        let rig = Rig()
        rig.controller.openFocusSettings()
        #expect(rig.systemSettings.focusOpened == 1)
        #expect(rig.controller.message == nil)
        rig.systemSettings.focusOpens = false
        rig.controller.openFocusSettings()
        #expect(rig.controller.message == .focusSettingsDidNotOpen)
    }

    /// An icon rule on the fixture's visible item, its checks over `box`, and the switch kept in `box.on` as
    /// settings.json keeps it.
    private static func iconRig(_ box: IconCheckTests.Box, interval: Int = 60) -> Rig {
        let rig = Rig([Rig.rule(1, .iconChanged(item: IconCheckTests.visible, intervalSeconds: interval))])
        rig.controller.iconSource = IconCheckTests.source(box)
        rig.controller.onCheckIconChanges = { box.on = $0 }
        return rig
    }

    @Test("R2.a of slice 14: an icon rule is checked at once and every interval, and fires once when its icon changes")
    func iconChecks() async {
        let box = IconCheckTests.Box()
        let rig = Self.iconRig(box)
        rig.controller.checkIconChanges = true
        await rig.controller.start(granted: [.screenRecording])
        await rig.settle { box.captures.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        #expect(rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(60)])
        #expect(rig.outcomes.isEmpty)
        box.grays = IconCheckTests.badged
        rig.clock.advance(by: 60)
        await rig.settle { box.captures.count == 2 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
        rig.clock.advance(by: 60)
        await rig.settle { box.captures.count == 3 && rig.clock.sleepingUntil.count == 1 }
        #expect(rig.outcomes == [.showedZone(.hidden, seconds: 10)])
    }

    @Test(
        "R2.e of slice 14: with Check Icon Changes off nothing is read; the switch starts and stops the checks",
        .tags(.negative))
    func iconSwitch() async {
        let box = IconCheckTests.Box()
        box.on = false
        let rig = Self.iconRig(box)
        await rig.controller.start(granted: [.screenRecording])
        await rig.settle()
        #expect(box.reads == 0 && box.captures.isEmpty)
        rig.controller.checkIconChanges = true
        await rig.settle { box.captures.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        rig.controller.checkIconChanges = false
        #expect(!box.on)
        await rig.settle()
        let reads = box.reads
        rig.clock.advance(by: 120)
        await rig.settle()
        #expect(box.reads == reads)
    }

    @Test(
        "Reset All Settings turns the saved switch off: the checks read it, stop, and the switch shows off",
        .tags(.negative))
    func iconReset() async {
        let box = IconCheckTests.Box()
        let rig = Self.iconRig(box)
        rig.controller.checkIconChanges = true
        await rig.controller.start(granted: [.screenRecording])
        await rig.settle { box.captures.count == 1 && !rig.clock.sleepingUntil.isEmpty }
        // settings.json was put back to its defaults behind the controller's back.
        box.on = false
        rig.clock.advance(by: 60)
        await rig.settle { rig.clock.sleepingUntil == [Rig.monday9.addingTimeInterval(120)] }
        #expect(box.reads == 1 && box.captures.count == 1)
        rig.controller.reloadSettings()
        #expect(!rig.controller.checkIconChanges)
        await rig.settle()
        rig.clock.advance(by: 120)
        await rig.settle()
        #expect(box.reads == 1 && box.captures.count == 1)
    }

    @Test(
        "SPEC-003 R2.a: a refused revert is logged with its reason, as a refused switch is (SPEC-FURL-2026-11-18-008 R1)",
        .tags(.negative))
    func refusedProfileRevertIsLogged() async throws {
        let everyday = UUID()
        let work = UUID()
        let studio = try #require(DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let builtIn = try #require(DisplayKey(uuid: "11111111-1111-1111-1111-111111111111"))
        let profileRule = Rule(
            id: Rig.id(1), name: "Studio Work", revertsWhenEnded: true,
            trigger: .displayConnected(display: studio, name: "Studio"), action: .switchProfile(work))
        let rig = Rig([profileRule])
        rig.profiles.ruleProfiles = [(everyday, "Everyday"), (work, "Work")]
        rig.profiles.activeRuleProfileID = everyday
        rig.displays.connected = [builtIn]
        await rig.controller.start(granted: [])

        rig.displays.report([builtIn, studio])
        #expect(rig.outcomes.last == .switchedProfile)
        // The items are being laid out again after the display change: the revert is refused, and the log says why.
        rig.profiles.result = .refused(.temporaryItems)
        rig.displays.report([builtIn])
        #expect(rig.profiles.requests == [work, everyday])
        #expect(rig.outcomes.last == .skipped(.identityUnstable))
    }

    @Test(
        "SPEC-003 R5: an import that keeps a held reverting rule keeps its hold until the condition ends; one that drops it ends the hold (SPEC-FURL-2026-11-18-008 R2)"
    )
    func importKeepsHoldsOfUnchangedRules() async {
        let darkHold = Rule(
            id: Rig.id(1), name: "Dark Hidden", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let rig = Rig([darkHold])
        rig.appearance.dark = false
        await rig.controller.start(granted: [])
        rig.appearance.report(dark: true)
        #expect(rig.holder.shown == [.hidden])

        await rig.controller.replaceRuleSet(RuleSet(rules: [darkHold]))
        #expect(rig.holder.shown == [.hidden])
        rig.appearance.report(dark: false)
        #expect(rig.holder.shown.isEmpty)

        rig.appearance.report(dark: true)
        #expect(rig.holder.shown == [.hidden])
        await rig.controller.replaceRuleSet(RuleSet(rules: []))
        #expect(rig.holder.shown.isEmpty)
    }

    @Test(
        "SPEC-003 R2.b: with room on the bar, a reverting rule's reveal holds the zone until its condition ends, and none is left when the condition ends before the bar answers (SPEC-FURL-2026-11-18-008 R5)"
    )
    func revertingRevealWithRoomHoldsUntilConditionEnds() async {
        let darkHold = Rule(
            id: Rig.id(1), name: "Dark Hidden", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let rig = Rig([darkHold])
        rig.appearance.dark = false
        rig.controller.revealOverflow = { _ in false }
        await rig.controller.start(granted: [])

        rig.appearance.report(dark: true)
        await rig.settle { rig.holder.shown == [.hidden] }
        #expect(rig.holder.shown == [.hidden])
        #expect(rig.clock.sleepingUntil.isEmpty)
        rig.appearance.report(dark: false)
        #expect(rig.holder.shown.isEmpty)

        var answer: CheckedContinuation<Bool, Never>?
        rig.controller.revealOverflow = { _ in
            await withCheckedContinuation { continuation in answer = continuation }
        }
        rig.appearance.report(dark: true)
        await rig.settle { answer != nil }
        rig.appearance.report(dark: false)
        answer?.resume(returning: false)
        await rig.settle()
        #expect(rig.holder.shown.isEmpty)
        #expect(rig.controller.diagnostics.leases == 0)
    }

    @Test(
        "SPEC-003 R3: without Location the current Wi-Fi name is nil and CoreWLAN is not asked (SPEC-FURL-2026-11-18-008 R5)",
        .tags(.negative))
    func wifiNameNeedsLocation() async {
        let rig = Rig([])
        var asked = 0
        rig.controller.currentWiFi = {
            asked += 1
            return "Studio-5G"
        }
        await rig.controller.start(granted: [])
        #expect(rig.controller.currentWiFiName == nil)
        #expect(asked == 0)
    }

    @Test(
        "SPEC-003 R2.c: deleting a held reverting rule releases its zone at once, and deleting a held profile rule reverts the profile (SPEC-FURL-2026-11-18-008 R5)"
    )
    func deletingHeldRulesReleasesThem() async throws {
        let everyday = UUID()
        let work = UUID()
        let studio = try #require(DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let builtIn = try #require(DisplayKey(uuid: "11111111-1111-1111-1111-111111111111"))
        let darkHold = Rule(
            id: Rig.id(1), name: "Dark Hidden", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let profileRule = Rule(
            id: Rig.id(2), name: "Studio Work", revertsWhenEnded: true,
            trigger: .displayConnected(display: studio, name: "Studio"), action: .switchProfile(work))
        let rig = Rig([darkHold, profileRule])
        rig.profiles.ruleProfiles = [(everyday, "Everyday"), (work, "Work")]
        rig.profiles.activeRuleProfileID = everyday
        rig.displays.connected = [builtIn]
        rig.appearance.dark = false
        await rig.controller.start(granted: [])

        rig.appearance.report(dark: true)
        #expect(rig.holder.shown == [.hidden])
        rig.controller.delete(darkHold.id)
        #expect(rig.holder.shown.isEmpty)

        rig.displays.report([builtIn, studio])
        #expect(rig.profiles.requests == [work])
        rig.controller.delete(profileRule.id)
        #expect(rig.profiles.requests == [work, everyday])
        #expect(rig.outcomes.last == .revertedProfile)
    }

    @Test(
        "SPEC-003 R2.a: revertsWhenEnded switches profile and reverts when display unplugs, and holds Hidden across overlapping rules"
    )
    func statefulProfileRevertAndMultiRuleHold() async throws {
        let everyday = UUID()
        let work = UUID()
        let studio = try #require(DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let builtIn = try #require(DisplayKey(uuid: "11111111-1111-1111-1111-111111111111"))

        let profileRule = Rule(
            id: Rig.id(1), name: "Studio Work", revertsWhenEnded: true,
            trigger: .displayConnected(display: studio, name: "Studio"), action: .switchProfile(work))
        let darkHold = Rule(
            id: Rig.id(2), name: "Dark Hidden", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let adapterHold = Rule(
            id: Rig.id(3), name: "Adapter Hidden", revertsWhenEnded: true,
            trigger: .powerAdapter(connected: true), action: .showZone(.hidden, seconds: 10))

        let rig = Rig([profileRule, darkHold, adapterHold])
        rig.profiles.ruleProfiles = [(everyday, "Everyday"), (work, "Work")]
        rig.profiles.activeRuleProfileID = everyday
        rig.displays.connected = [builtIn]
        rig.appearance.dark = false
        rig.power.reading = PowerReading(batteryPercent: 80, onAdapter: false)
        await rig.controller.start(granted: [])
        #expect(rig.displays.isRunning && rig.appearance.isRunning && rig.power.isRunning)

        // Plug in Studio Display -> switches to Work; unplug -> reverts to Everyday + logs revertedProfile!
        rig.displays.report([builtIn, studio])
        #expect(rig.profiles.requests == [work])
        #expect(rig.outcomes.last == .switchedProfile)
        rig.displays.report([builtIn])
        #expect(rig.profiles.requests == [work, everyday])
        #expect(rig.outcomes.last == .revertedProfile)

        // Turn on both Dark Mode and Power Adapter -> both hold Hidden without arming an expiry timer!
        rig.appearance.report(dark: true)
        rig.power.report(PowerReading(batteryPercent: 80, onAdapter: true))
        #expect(rig.holder.shown == [.hidden])
        #expect(rig.clock.sleepingUntil.isEmpty)
        #expect(rig.outcomes.suffix(2) == [.heldZone(.hidden), .heldZone(.hidden)])

        // Ending Dark Mode alone keeps Hidden open because Adapter Hidden still holds it (RULE-09)!
        rig.appearance.report(dark: false)
        #expect(rig.holder.shown == [.hidden])
        // Ending Power Adapter releases the last hold!
        rig.power.report(PowerReading(batteryPercent: 80, onAdapter: false))
        #expect(rig.holder.shown.isEmpty)
    }

    @Test(
        "SPEC-003 R2.b & R2.c: disabling a reverting rule releases its hold immediately, and overflow opens/closes Secondary Bar without holder lease"
    )
    func disableReleasesHoldAndOverflowRoutesToSecondaryBar() async {
        let darkHold = Rule(
            id: Rig.id(1), name: "Dark Hidden", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let timedRule = Rule(
            id: Rig.id(2), name: "Timed Overflow",
            trigger: Self.finder, action: .showZone(.hidden, seconds: 10))
        let rig = Rig([darkHold, timedRule])
        rig.appearance.dark = false
        await rig.controller.start(granted: [])

        // R2.c: Turn on Dark Mode -> held; disable rule -> immediately released!
        rig.appearance.report(dark: true)
        #expect(rig.holder.shown == [.hidden])
        rig.controller.setEnabled(darkHold.id, false)
        #expect(rig.holder.shown.isEmpty)

        // R2.b: Overflow callback returns true -> opens overflow without calling holder.beginRuleLease, and closes after 10 s!
        var overflowOpened: [Zone] = []
        var overflowClosed: [Zone] = []
        rig.controller.revealOverflow = { zone in
            overflowOpened.append(zone)
            return true
        }
        rig.controller.endOverflow = { zone in
            overflowClosed.append(zone)
        }
        rig.holder.begun.removeAll()
        rig.apps.handler?(.activated("com.apple.finder"))
        await rig.settle { overflowOpened == [.hidden] }
        #expect(overflowOpened == [.hidden])
        #expect(rig.holder.begun.isEmpty)
        rig.clock.advance(by: 10)
        await rig.settle { overflowClosed == [.hidden] }
        #expect(overflowClosed == [.hidden])
    }

    @Test(
        "SPEC-003 R1.b, R3.a-c: Wi-Fi deadline timer fires after 10 s, testRule runs finite action without running shell, and clearLog empties log"
    )
    func wifiDeadlineTimerTestRuleAndClearLog() async {
        let offlineRule = Rule(
            id: Rig.id(1), name: "Offline", revertsWhenEnded: true,
            trigger: .wifiDisconnected, action: .showZone(.hidden, seconds: 15))
        let unapprovedShell = Rule(
            id: Rig.id(2), name: "Shell", revertsWhenEnded: true,
            trigger: .shellCommand(ShellCheck(command: "echo secret", intervalSeconds: 60)),
            action: .showZone(.alwaysHidden, seconds: 12))
        let rig = Rig([offlineRule, unapprovedShell])
        rig.wifi.name = "Home"
        rig.controller.currentWiFi = { "Studio-5G" }
        await rig.controller.start(granted: [.location])
        #expect(rig.controller.currentWiFiName == "Studio-5G")

        // Lose Wi-Fi -> waits 10 s on ManualClock, then fires Offline!
        rig.wifi.join(nil)
        #expect(rig.holder.shown.isEmpty)
        rig.clock.advance(by: 10)
        await rig.settle { rig.holder.shown == [.hidden] }
        #expect(rig.holder.shown == [.hidden])
        rig.wifi.join("Home")
        #expect(rig.holder.shown.isEmpty)

        // R3.a & R3.c: testRule on unapproved reverting shell rule runs action for finite 12 s without running shell!
        rig.controller.testRule(unapprovedShell.id)
        #expect(rig.runner.commands.isEmpty)
        #expect(rig.holder.shown == [.alwaysHidden])
        #expect(rig.outcomes.last == .showedZone(.alwaysHidden, seconds: 12))
        rig.clock.advance(by: 12)
        await rig.settle { rig.holder.shown.isEmpty }
        #expect(rig.holder.shown.isEmpty)

        // R3.b: clearLog empties entries and updates store.
        #expect(!rig.controller.log.entries.isEmpty)
        rig.controller.clearLog()
        #expect(rig.controller.log.entries.isEmpty)
        #expect(rig.logStore.log.entries.isEmpty)
    }

    @Test(
        "async revealOverflow cancellation, user-collapse stale-hold cleanup, stopped-source release, and nested/manual profile revert"
    )
    func asyncRevealRaceCollapseCleanupStoppedSourceAndProfileStack() async {
        // 1. F1/A1: Rapid condition end while revealOverflow is suspended must not leak an orphan hold.
        let appHold = Rule(
            id: Rig.id(31), name: "RapidApp", revertsWhenEnded: true,
            trigger: .appActivated(bundleIdentifier: "com.apple.Terminal"),
            action: .showZone(.hidden, seconds: 10))
        let raceRig = Rig([appHold])
        var resumeOverflow: CheckedContinuation<Bool, Never>?
        var closedZones: [Zone] = []
        raceRig.controller.revealOverflow = { _ in
            await withCheckedContinuation { continuation in
                resumeOverflow = continuation
            }
        }
        raceRig.controller.endOverflow = { closedZones.append($0) }
        await raceRig.controller.start(granted: [])

        raceRig.apps.handler?(.activated("com.apple.Terminal"))
        await raceRig.settle { resumeOverflow != nil }
        // Condition ends BEFORE revealOverflow returns!
        raceRig.apps.handler?(.activated("com.apple.finder"))
        resumeOverflow?.resume(returning: true)
        await raceRig.settle { closedZones == [.hidden] }
        #expect(closedZones == [.hidden])
        #expect(raceRig.controller.diagnostics.leases == 0)

        // 2. F2/A2 & F3/A6: User collapse clears stale .distantFuture so a subsequent finite rule expires on time,
        // and revoking Bluetooth permission immediately ends active Bluetooth holds.
        let darkHold = Rule(
            id: Rig.id(32), name: "DarkHold", revertsWhenEnded: true,
            trigger: .systemAppearance(dark: true), action: .showZone(.hidden, seconds: 10))
        let finiteRule = Rule(
            id: Rig.id(33), name: "FiniteShow", revertsWhenEnded: false,
            trigger: .appActivated(bundleIdentifier: "com.apple.Notes"),
            action: .showZone(.hidden, seconds: 10))
        let btHold = Rule(
            id: Rig.id(34), name: "BTHold", revertsWhenEnded: true,
            trigger: .bluetoothConnected(nameContains: "AirPods"),
            action: .showItem(BarFixture.key("x"), seconds: 10))
        let holdRig = Rig([darkHold, finiteRule, btHold])
        var holdEvents: [RulesEvent] = []
        holdRig.controller.onEvent = { holdEvents.append($0) }
        holdRig.controller.noteReading(BarFixture.reading(), mainMenuBarOnScreen: true)
        await holdRig.controller.start(granted: [.bluetooth])

        holdRig.appearance.report(dark: true)
        #expect(holdRig.holder.shown == [.hidden])
        holdRig.holder.collapseByUser()
        #expect(holdRig.holder.shown.isEmpty)

        // Finite 10 s rule fires after user collapsed DarkHold -> MUST expire after 10 s!
        holdRig.apps.handler?(.activated("com.apple.Notes"))
        #expect(holdRig.holder.shown == [.hidden])
        holdRig.clock.advance(by: 10)
        await holdRig.settle { holdRig.holder.shown.isEmpty }
        #expect(holdRig.holder.shown.isEmpty)

        // Bluetooth hold on .alwaysHidden item releases and logs .alwaysHidden when Bluetooth permission is revoked!
        holdRig.bluetooth.handler?(.connected(id: "aa:bb", name: "AirPods"))
        #expect(holdRig.holder.shown == [.alwaysHidden])
        holdRig.controller.permissionsChanged(granted: [])
        #expect(holdRig.holder.shown.isEmpty)
        #expect(holdEvents.contains(.leaseEnded(.alwaysHidden, reason: "disabled")))

        // 3. A4/U7.1: Nested profile revert stack (Everyday -> Work -> Coding -> Work -> Everyday) + manual override protection.
        let everyday = Rig.id(101)
        let work = Rig.id(102)
        let coding = Rig.id(103)
        let gaming = Rig.id(104)
        let studio = DisplayKey(uuid: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let r1 = Rule(
            id: Rig.id(41), name: "DockedWork", revertsWhenEnded: true,
            trigger: .displayConnected(display: studio, name: "Studio"),
            action: .switchProfile(work))
        let r2 = Rule(
            id: Rig.id(42), name: "XcodeCoding", revertsWhenEnded: true,
            trigger: .appActivated(bundleIdentifier: "com.apple.dt.Xcode"),
            action: .switchProfile(coding))
        let profRig = Rig([r1, r2])
        profRig.profiles.ruleProfiles = [
            (everyday, "Everyday"), (work, "Work"), (coding, "Coding"), (gaming, "Gaming"),
        ]
        profRig.profiles.activeRuleProfileID = everyday
        await profRig.controller.start(granted: [])

        profRig.displays.report([studio])
        #expect(profRig.profiles.activeRuleProfileID == work)
        profRig.apps.handler?(.activated("com.apple.dt.Xcode"))
        #expect(profRig.profiles.activeRuleProfileID == coding)
        // Leaving Xcode while display is still connected reverts to Work (not stuck on Coding)!
        profRig.apps.handler?(.activated("com.apple.finder"))
        #expect(profRig.profiles.activeRuleProfileID == work)
        // Disconnecting display reverts to Everyday!
        profRig.displays.report([])
        #expect(profRig.profiles.activeRuleProfileID == everyday)

        // Manual switch to Gaming while DockedWork is active is NOT clobbered when display disconnects!
        profRig.displays.report([studio])
        #expect(profRig.profiles.activeRuleProfileID == work)
        profRig.profiles.activeRuleProfileID = gaming
        profRig.displays.report([])
        #expect(profRig.profiles.activeRuleProfileID == gaming)

        // 4. R2-A3: Rapid same-rule flap (fire -> end -> re-fire while Task 1 is suspended in revealOverflow)
        // must not cancel Task 2 or call endOverflow underneath Task 2!
        let flapRule = Rule(
            id: Rig.id(51), name: "Flap", revertsWhenEnded: true,
            trigger: .appActivated(bundleIdentifier: "com.apple.Terminal"),
            action: .showZone(.hidden, seconds: 10))
        let flapRig = Rig([flapRule])
        var continuations: [CheckedContinuation<Bool, Never>] = []
        var flapEndedZones: [Zone] = []
        flapRig.controller.revealOverflow = { _ in
            await withCheckedContinuation { cont in
                continuations.append(cont)
            }
        }
        flapRig.controller.endOverflow = { zone in flapEndedZones.append(zone) }
        await flapRig.controller.start(granted: [])
        flapRig.apps.handler?(.activated("com.apple.finder"))  // baseline

        // Fire 1 -> end -> Fire 2 before Continuation 1 resumes:
        flapRig.apps.handler?(.activated("com.apple.Terminal"))
        await flapRig.settle { continuations.count == 1 }
        flapRig.apps.handler?(.activated("com.apple.finder"))
        flapRig.apps.handler?(.activated("com.apple.Terminal"))
        await flapRig.settle { continuations.count == 2 }

        // Task 1 resumes first (cancelled) with true — must NOT call endOverflow while Task 2 is still pending for .hidden!
        continuations[0].resume(returning: true)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(flapEndedZones.isEmpty)

        // Task 2 resumes with true — registers overflow lease cleanly!
        continuations[1].resume(returning: true)
        await flapRig.settle { flapRig.controller.diagnostics.leases == 1 }
        #expect(flapRig.controller.diagnostics.leases == 1)
    }
}

/// What the rules tell the log (R8 of slice 9, DIAG-03): case names, counts and exit codes only.
@Suite("Rules log lines")
struct RulesEventLogTests {
    @Test(
        "each line names kinds and numbers, never a rule, an item, a network, a device or a command", .tags(.negative))
    func lines() {
        let events: [RulesEvent] = [
            .loaded(rules: 3, notLoaded: 1, setAside: true),
            .outcome(
                trigger: RuleTrigger.wifiJoined(networkName: "Home-5G").logName, .showedZone(.hidden, seconds: nil)),
            .outcome(
                trigger: RuleTrigger.shellCommand(ShellCheck(command: "touch x", intervalSeconds: 60)).logName,
                .skipped(.notApproved)),
            .outcome(trigger: "bluetooth", .failed(.itemNotFound)),
            .sources([.clock, .shell]), .leaseEnded(.alwaysHidden, reason: "quit"), .checked(.failed(1)), .approved,
            .approvalFailed(-25293),
        ]
        let lines = events.map(\.logLine)
        #expect(
            lines == [
                "Rules loaded: 3, not loaded 1, rules.json set aside",
                "Rule fired (wifi): showed hidden until its window ends",
                "Rule skipped (shell): not-approved",
                "Rule failed (bluetooth): item-not-found",
                "Rule sources: clock, shell",
                "Rule lease ended (always-hidden): quit",
                "Rule check: exit 1",
                "Approved a command",
                "Could not approve a command: keychain -25293",
            ])
        #expect(!lines.joined().contains("Home-5G"))
        #expect(!lines.joined().contains("touch"))
    }

    @Test(
        "AppleScript rules' lines name kinds and outcomes, never a script or an app (R6 of SPEC-FURL-2026-11-10-006)",
        .tags(.negative))
    func appleScriptLines() {
        let trigger = RuleTrigger.appleScript(
            AppleScriptCheck(target: "com.example.secret", script: "return \"secret\"", intervalSeconds: 60))
        let events: [RulesEvent] = [
            .outcome(trigger: trigger.logName, .skipped(.needsAutomation)),
            .outcome(trigger: trigger.logName, .showedZone(.hidden, seconds: 10)), .sources([.appleScript, .clock]),
            .appleScriptChecked(.ran(.failed(1))), .appleScriptChecked(.skipped(.denied)), .approvedScript,
            .scriptApprovalFailed(-25293),
        ]
        let lines = events.map(\.logLine)
        #expect(
            lines == [
                "Rule skipped (applescript): needs-automation",
                "Rule fired (applescript): showed hidden for 10 s",
                "Rule sources: applescript, clock",
                "AppleScript check: exit 1",
                "AppleScript check: not run, automation denied",
                "Approved an AppleScript",
                "Could not approve an AppleScript: keychain -25293",
            ])
        #expect(!lines.joined().contains("secret"))
    }

}
