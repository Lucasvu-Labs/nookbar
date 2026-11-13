import Foundation
import NookBarCore
import Testing

/// AppleScript rules in NookBarCore (RULE-14, SPEC-FURL-2026-11-10-006, ADR-FURL-2026-11-10-004): the trigger as
/// `rules.json` keeps it, the editor's checks, the bytes an approval signs, Automation's answers and the launch of a
/// check. Nothing here runs a process or AppleScript.
@Suite("AppleScript rules")
struct AppleScriptRuleTests {
    static let music = "com.apple.Music"
    static let playing = #"tell application "Music" to player state is playing"#
    static let account = UserAccount(name: "anh", home: "/Users/anh")

    func rule(_ check: AppleScriptCheck, name: String = "Music") -> Rule {
        Rule(name: name, trigger: .appleScript(check), action: .showZone(.hidden, seconds: 10))
    }

    func refusal(_ check: AppleScriptCheck) -> RuleEditError? {
        if case .failure(let error) = RuleEditCheck.checked(rule(check), profiles: []) {
            return error
        }
        return nil
    }

    @Test("rules.json keeps an AppleScript rule's target, script, interval and approval (R1)")
    func roundTrip() throws {
        let check = AppleScriptCheck(
            target: Self.music, script: Self.playing, intervalSeconds: 300, approval: Data([1, 2, 3]))
        let written = try JSONEncoder().encode(RuleSet(rules: [rule(check)]))
        let object = try #require(JSONSerialization.jsonObject(with: written) as? [String: Any])
        let rules = try #require(object["rules"] as? [[String: Any]])
        let trigger = try #require(rules.first?["trigger"] as? [String: Any])
        #expect(trigger["kind"] as? String == "appleScript")
        #expect(trigger["target"] as? String == Self.music)
        #expect(trigger["script"] as? String == Self.playing)
        #expect(trigger["intervalSeconds"] as? Int == 300)
        #expect(trigger["approval"] as? String == "AQID")
        let read = try JSONDecoder().decode(RuleSet.self, from: written)
        #expect(read.rules.map(\.trigger) == [.appleScript(check)])
        #expect(read.notLoaded == 0)
    }

    @Test("an AppleScript rule without its target or script is not loaded and is written back as it was (U3)")
    func incompleteKeptAsWritten() throws {
        let document = Data(
            #"""
            {"rules": [{"id": "00000000-0000-4000-8000-000000000001", "name": "Half", "isEnabled": true,
              "trigger": {"kind": "appleScript", "script": "true", "intervalSeconds": 60},
              "action": {"kind": "showZone", "zone": "hidden", "seconds": 10}}]}
            """#.utf8)
        let read = try JSONDecoder().decode(RuleSet.self, from: document)
        #expect(read.rules.isEmpty)
        #expect(read.notLoaded == 1)
        let again = try JSONDecoder().decode(RuleSet.self, from: try JSONEncoder().encode(read))
        #expect(again.notLoaded == 1)
        #expect(again.keptAsWritten == read.keptAsWritten)
    }

    @Test("a check's interval stays within 60 to 86,400 seconds")
    func clampsInterval() {
        let short = rule(AppleScriptCheck(target: Self.music, script: "true", intervalSeconds: 5)).clamped()
        let long = rule(AppleScriptCheck(target: Self.music, script: "true", intervalSeconds: 200_000)).clamped()
        #expect(
            short.trigger == .appleScript(AppleScriptCheck(target: Self.music, script: "true", intervalSeconds: 60)))
        #expect(
            long.trigger == .appleScript(AppleScriptCheck(target: Self.music, script: "true", intervalSeconds: 86_400)))
    }

    @Test("the editor keeps a good rule with its target trimmed (R1.a)")
    func keepsGoodRule() throws {
        let checked = try RuleEditCheck.checked(
            rule(AppleScriptCheck(target: "  com.apple.Music ", script: Self.playing, intervalSeconds: 300)),
            profiles: []
        ).get()
        #expect(
            checked.trigger
                == .appleScript(AppleScriptCheck(target: Self.music, script: Self.playing, intervalSeconds: 300)))
    }

    @Test(
        "an empty, long or hidden-character script, and a missing or malformed target, are refused (R1.b)",
        .tags(.negative))
    func refusals() {
        func script(_ text: String) -> AppleScriptCheck {
            AppleScriptCheck(target: Self.music, script: text, intervalSeconds: 60)
        }
        func target(_ text: String) -> AppleScriptCheck {
            AppleScriptCheck(target: text, script: "true", intervalSeconds: 60)
        }
        #expect(refusal(script("")) == .script(.empty))
        #expect(refusal(script(String(repeating: "a", count: 2001))) == .script(.tooLong))
        #expect(refusal(script("tell application \"Music\"\nplay")) == .script(.hiddenCharacters))
        #expect(refusal(script("return \u{202E}eurt")) == .script(.hiddenCharacters))
        #expect(refusal(script(String(repeating: "a", count: 2000))) == nil)
        #expect(refusal(target("   ")) == .missingApp)
        #expect(refusal(target("com apple Music")) == .missingApp)
        #expect(refusal(target("-e")) == .missingApp)
        #expect(refusal(target("com.apple.Music\n")) == nil)
        #expect(refusal(target("com.apple.Mu$ic")) == .missingApp)
        #expect(refusal(target(String(repeating: "a", count: 256))) == .missingApp)
        #expect(refusal(target("com.example.Weather-Widget2")) == nil)
    }

    @Test(
        "a shell approval signs the same bytes as before; an AppleScript's names its context, target and script (R1.d)")
    func signedMessages() {
        #expect(
            ApprovedText.shell("pgrep -x Slack").signedMessage
                == Data("com.lucasvu-labs.nookbar.script-rule.v1\npgrep -x Slack".utf8))
        #expect(
            ApprovedText.appleScript("return true", target: Self.music).signedMessage
                == Data("com.lucasvu-labs.nookbar.applescript-rule.v1\ncom.apple.Music\nreturn true".utf8))
    }

    @Test("the same text as a shell command, or for another target, signs other bytes (R1.d)", .tags(.negative))
    func approvalsDoNotCross() {
        let script = ApprovedText.appleScript("return true", target: Self.music).signedMessage
        #expect(script != ApprovedText.shell("return true").signedMessage)
        #expect(script != ApprovedText.appleScript("return true", target: "com.apple.TV").signedMessage)
    }

    @Test("Automation's answers read as macOS's status codes say")
    func automationStates() {
        #expect(AutomationState.of(status: 0) == .granted)
        #expect(AutomationState.of(status: -1743) == .denied)
        #expect(AutomationState.of(status: -1744) == .notAsked)
        #expect(AutomationState.of(status: -600) == .notRunning)
        #expect(AutomationState.of(status: -50) == .unknown(-50))
        #expect(
            [AutomationState.granted, .denied, .notAsked, .notRunning, .unknown(-50)].map(\.logName) == [
                "allowed", "denied", "not asked", "not running", "status -50",
            ])
    }

    @Test("a check runs zsh -f, which execs osascript with the wrapper, the target and the script after it (R2.a)")
    func launch() {
        let launch = ShellLaunch.plan(appleScript: Self.playing, target: Self.music, account: Self.account)
        #expect(launch.executable == "/bin/zsh")
        #expect(
            launch.arguments == [
                "/bin/zsh", "-f", "-c", ShellLaunch.appleScriptCommand, "nookbar-applescript", Self.music, Self.playing,
            ])
        #expect(
            launch.environment == [
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/anh", "USER": "anh", "LOGNAME": "anh",
                "LANG": "en_US.UTF-8",
            ])
        #expect(launch.directory == "/Users/anh")
        #expect(
            ShellLaunch.appleScriptCommand
                == "exec /usr/bin/osascript -e 'on run argv'"
                + " -e 'if running of application id (item 1 of argv) is false then error number -600'"
                + " -e 'set nookbarResult to run script (item 2 of argv)'"
                + " -e 'if nookbarResult is false then error number 1'"
                + " -e 'if class of nookbarResult is integer and nookbarResult is not 0 then error number 1'"
                + " -e 'end run' \"$1\" \"$2\"")
        #expect(ShellLaunch.appleScriptWrapper.allSatisfy { !$0.contains("'") })
    }

    @Test("the script never reaches the shell's command string, only its last argument (R2.c, INV3)", .tags(.negative))
    func scriptStaysAnArgument() {
        let tricky = #"do shell script "touch /tmp/x" & "$(id)" & "'; exit""#
        let launch = ShellLaunch.plan(appleScript: tricky, target: Self.music, account: Self.account)
        #expect(launch.arguments.last == tricky)
        #expect(launch.arguments[3] == ShellLaunch.appleScriptCommand)
        #expect(!launch.arguments[3].contains("touch"))
        #expect(!launch.arguments[3].contains(Self.music))
    }

    @Test("only a run that exited 0 is true; each outcome logs no script or target")
    func outcomes() {
        #expect(AppleScriptOutcome.ran(.succeeded).isTrue)
        #expect(!AppleScriptOutcome.ran(.failed(1)).isTrue)
        #expect(!AppleScriptOutcome.ran(.timedOut).isTrue)
        #expect(!AppleScriptOutcome.skipped(.granted).isTrue)
        #expect(!AppleScriptOutcome.skipped(.notRunning).isTrue)
        #expect(
            [
                AppleScriptOutcome.ran(.succeeded), .ran(.failed(1)), .ran(.timedOut), .skipped(.notRunning),
                .skipped(.denied), .skipped(.notAsked), .skipped(.unknown(-1708)),
            ].map(\.logName) == [
                "exit 0", "exit 1", "timed out", "not run, automation not running", "not run, automation denied",
                "not run, automation not asked", "not run, automation status -1708",
            ])
    }
}
