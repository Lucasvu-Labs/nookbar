import Foundation
import NookBarCore
import Testing

/// The rule editor's checks and the commands it may approve (R1, R4 of slice 9, ADR-FURL-2026-10-22-006).
@Suite("Rule editor checks")
struct RuleEditTests {
    func rule(
        _ name: String = "Office", _ trigger: RuleTrigger = .wifiJoined(networkName: "Office"),
        _ action: RuleAction = .showZone(.hidden, seconds: 10)
    ) -> Rule {
        Rule(name: name, trigger: trigger, action: action)
    }

    func check(_ rule: Rule, profiles: Set<UUID> = []) -> RuleEditError? {
        if case .failure(let error) = RuleEditCheck.checked(rule, profiles: profiles) {
            return error
        }
        return nil
    }

    @Test("a good rule is kept with its name trimmed and its values inside the limits (R1.a)")
    func keeps() throws {
        let checked = try RuleEditCheck.checked(
            rule(
                "  Office  ", .appActivated(bundleIdentifier: " com.apple.finder "), .showZone(.hidden, seconds: 9999)),
            profiles: []
        ).get()
        #expect(checked.name == "Office")
        #expect(checked.trigger == .appActivated(bundleIdentifier: "com.apple.finder"))
        #expect(checked.action == .showZone(.hidden, seconds: 3600))
    }

    @Test(
        "a blank or long name, no app, a bad network, no device text or an empty window is refused (R1.c)",
        .tags(.negative))
    func refusals() {
        #expect(check(rule("   ")) == .name(.empty))
        #expect(check(rule(String(repeating: "n", count: 65))) == .name(.tooLong))
        #expect(check(rule("Tab\there")) == .name(.invalidCharacters))
        #expect(check(rule("App", .appQuit(bundleIdentifier: "  "))) == .missingApp)
        #expect(check(rule("Wi-Fi", .wifiJoined(networkName: ""))) == .invalidNetwork)
        #expect(check(rule("Wi-Fi", .wifiJoined(networkName: String(repeating: "ơ", count: 17)))) == .invalidNetwork)
        #expect(check(rule("Wi-Fi", .wifiJoined(networkName: String(repeating: "a", count: 32)))) == nil)
        #expect(check(rule("BT", .bluetoothConnected(nameContains: " "))) == .missingDevice)
        #expect(check(rule("BT", .bluetoothConnected(nameContains: nil))) == nil)
        #expect(
            check(rule("Time", .timeWindow(TimeWindow(startMinute: 540, endMinute: 540)))) == .sameStartAndEnd)
        let missing = UUID()
        #expect(check(rule("Profile", .powerAdapter(connected: true), .switchProfile(missing))) == .missingProfile)
        #expect(
            check(rule("Profile", .powerAdapter(connected: true), .switchProfile(missing)), profiles: [missing]) == nil)
        #expect(check(rule("Away", .wifiNotMatching(networkName: ""))) == .invalidNetwork)
        #expect(
            check(rule("Away", .wifiNotMatching(networkName: String(repeating: "ơ", count: 17)))) == .invalidNetwork)
        #expect(check(rule("Away", .wifiNotMatching(networkName: "Home"))) == nil)
        #expect(check(rule("BTDrop", .bluetoothDisconnected(nameContains: "   "))) == .missingDevice)
        #expect(check(rule("BTDrop", .bluetoothDisconnected(nameContains: nil))) == nil)
        #expect(check(rule("Display", .displayConnected(display: .unset, name: nil))) == .missingDisplay)
    }

    @Test(
        "a command with a hidden character, over 2,000 characters or empty cannot be approved (R4.e)",
        .tags(.negative))
    func commands() {
        #expect(CommandText.problem(in: "pgrep -x Slack") == nil)
        #expect(CommandText.problem(in: "pgrep -x 'Trình duyệt'") == nil)
        #expect(CommandText.problem(in: "") == .empty)
        #expect(CommandText.problem(in: String(repeating: "a", count: 2000)) == nil)
        #expect(CommandText.problem(in: String(repeating: "a", count: 2001)) == .tooLong)
        for hidden in ["\u{202E}", "\u{200B}", "\n", "\t", "\u{2028}", "\u{2029}", "\u{E000}", "\u{0378}"] {
            #expect(
                CommandText.problem(in: "echo a\(hidden)b") == .hiddenCharacters,
                "\(hidden.unicodeScalars.first!.value)")
        }
        let shell = rule("Shell", .shellCommand(ShellCheck(command: "echo \u{202E}kcatta", intervalSeconds: 60)))
        #expect(check(shell) == .command(.hiddenCharacters))
    }

    @Test("an approval signs the context, a line feed and the command in UTF-8")
    func signedMessage() {
        #expect(
            CommandText.signedMessage("test -d \"$HOME\"")
                == Data("com.lucasvu-labs.nookbar.script-rule.v1\ntest -d \"$HOME\"".utf8))
    }
}

/// How NookBar starts an approved command (R5 of slice 9, RULE-12, ADR-FURL-2026-10-22-006).
@Suite("Shell launch")
struct ShellLaunchTests {
    let account = UserAccount(name: "anh", home: "/Users/anh")

    @Test("zsh -f -c with the command, five variables from the user database, in the home folder (R5.a)")
    func plan() {
        let launch = ShellLaunch.plan(command: "test -d \"$HOME\"", account: account)
        #expect(launch.executable == "/bin/zsh")
        #expect(launch.arguments == ["/bin/zsh", "-f", "-c", "test -d \"$HOME\""])
        #expect(
            launch.environment == [
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/anh", "USER": "anh", "LOGNAME": "anh",
                "LANG": "en_US.UTF-8",
            ])
        #expect(launch.directory == "/Users/anh")
    }

    @Test("nothing of NookBar's own environment reaches the command (R5.b)", .tags(.negative))
    func noInheritedEnvironment() {
        let launch = ShellLaunch.plan(command: "env", account: account)
        #expect(launch.environment["SECRET_TOKEN"] == nil)
        #expect(launch.environment["ZDOTDIR"] == nil)
        #expect(launch.environment.count == 5)
        #expect(!launch.arguments.contains("-l") && !launch.arguments.contains("-i"))
    }

    @Test("only exit 0 is true; another status, a signal, a timeout or no start is false (R4.b)")
    func outcomes() {
        #expect(ShellOutcome.of(waitStatus: 0) == .succeeded)
        #expect(ShellOutcome.of(waitStatus: 1 << 8) == .failed(1))
        #expect(ShellOutcome.of(waitStatus: 127 << 8) == .failed(127))
        #expect(ShellOutcome.of(waitStatus: 9) == .signalled(9))
        #expect(ShellOutcome.succeeded.isTrue)
        #expect(![ShellOutcome.failed(1), .signalled(15), .timedOut, .notStarted(2)].contains { $0.isTrue })
    }
}
