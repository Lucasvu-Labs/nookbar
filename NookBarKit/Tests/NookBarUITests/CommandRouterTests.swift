import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// What a command did, recorded instead of done.
@MainActor
final class CommandRig {
    static let work = UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))
    static let workshop = UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 2))

    let router = CommandRouter()
    var calls: [String] = []
    var events: [CommandEvent] = []
    var items: [(key: ItemKey, name: String)]? = [
        (FakeArrangeBar.key("wifi"), "Wi-Fi"), (FakeArrangeBar.key("bt"), "Bluetooth"),
        (FakeArrangeBar.key("slack"), "Slack"),
    ]
    var profiles: [(id: UUID, name: String)] = [(work, "Work"), (workshop, "Workshop")]
    var switchResult = ProfileRequestResult.accepted
    var clickResult = ClickResult.clicked(.menuClosed)
    var focusRefusal: ArrangeReason?

    init() {
        router.onEvent = { [unowned self] in events.append($0) }
    }

    func connect() {
        router.connect(
            CommandHandlers(
                toggle: { [unowned self] zone in calls.append("toggle \(zone.rawValue)") },
                show: { [unowned self] zone, seconds in calls.append("show \(zone.rawValue) \(seconds)") },
                hide: { [unowned self] in calls.append("hide") },
                openSecondaryBar: { [unowned self] in calls.append("bar") },
                openQuickSearch: { [unowned self] in calls.append("search") },
                openSettings: { [unowned self] section in calls.append("settings \(section.rawValue)") },
                toggleFocusMode: { [unowned self] source in
                    calls.append("focus \(source.rawValue)")
                    return focusRefusal
                },
                profiles: { [unowned self] in profiles },
                requestProfile: { [unowned self] id, source in
                    calls.append("profile \(id == Self.work ? "work" : "workshop") \(source.rawValue)")
                    return switchResult
                },
                items: { [unowned self] in items },
                click: { [unowned self] key, button in
                    calls.append("click \(key.text) \(button.rawValue)")
                    return clickResult
                }))
    }

    /// Lets the router's queued commands run.
    func settle() async {
        for _ in 0..<20 {
            await Task.yield()
        }
    }
}

@MainActor
@Suite("Command router")
struct CommandRouterTests {
    @Test("R1.a: a toggle link runs the icon's path once and logs its kind, source and result")
    func toggleLink() async throws {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        let result = await rig.router.open(try #require(URL(string: "nookbar://toggle")))
        #expect(result == .done)
        #expect(rig.calls == ["toggle hidden"])
        #expect(rig.events.map(\.logLine) == ["Command toggle from url: done"])
    }

    @Test("R1.b, R1.c, R1.e: Always hidden, a show held 3600 s, Settings at General, the other links' paths")
    func links() async throws {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        for link in [
            "nookbar://toggle?zone=always-hidden", "nookbar://show?zone=hidden&seconds=99999",
            "nookbar://settings?section=unknown", "nookbar://hide", "nookbar://bar", "nookbar://search",
            "nookbar://focus",
        ] {
            await rig.router.open(try #require(URL(string: link)))
        }
        #expect(
            rig.calls == [
                "toggle always-hidden", "show hidden 3600", "settings general", "hide", "bar", "search",
                "focus automation",
            ])
    }

    @Test(
        "R1.d: a link NookBar does not handle runs nothing and is logged as ignored, with none of its text",
        .tags(.negative))
    func ignoredLinks() async throws {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        for link in ["nookbar://toggle?zone=bogus", "nookbar://show?seconds=abc", "nookbar://approve?command=x"] {
            #expect(await rig.router.open(try #require(URL(string: link))) == nil)
        }
        #expect(rig.calls.isEmpty)
        #expect(rig.events == Array(repeating: .ignored(from: .url), count: 3))
        #expect(rig.events.allSatisfy { !$0.logLine.contains("approve") && !$0.logLine.contains("bogus") })
        #expect(rig.events.first?.logLine == "Command ignored from url: not a link NookBar handles")
    }

    @Test("R1.e, R4.b: a profile by ID, or by its only exact or prefix match; two prefix matches choose nothing")
    func profiles() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        #expect(await rig.router.perform(.switchProfile(.name("work")), source: .appleScript) == .done)
        #expect(
            await rig.router.perform(.switchProfile(.name("Wor")), source: .appleScript)
                == .failed(.notFound(.profile)))
        #expect(await rig.router.perform(.switchProfile(.id(CommandRig.workshop)), source: .url) == .done)
        #expect(
            await rig.router.perform(.switchProfile(.id(UUID())), source: .shortcuts) == .failed(.notFound(.profile)))
        #expect(rig.calls == ["profile work automation", "profile workshop automation"])
    }

    @Test("R2.b, R4.a: click item \"wi\" clicks Wi-Fi with the left button, secondary with the right")
    func clickItem() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        #expect(await rig.router.perform(.clickItem(name: "wi", secondary: false), source: .appleScript) == .done)
        #expect(await rig.router.perform(.clickItem(name: "wi", secondary: true), source: .appleScript) == .done)
        let wifi = FakeArrangeBar.key("wifi").text
        #expect(rig.calls == ["click \(wifi) left", "click \(wifi) right"])
    }

    @Test("R2.c: no item matches, so nothing is clicked and the failure is not found", .tags(.negative))
    func noItem() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        let result = await rig.router.perform(.clickItem(name: "Nope", secondary: false), source: .appleScript)
        #expect(result == .failed(.notFound(.item)))
        #expect(CommandFailure.notFound(.item).scriptErrorNumber == -1728)
        #expect(rig.calls.isEmpty)
    }

    @Test(
        "R2.d, R5.c: without Accessibility list items fails, show still runs, a switch reports Accessibility",
        .tags(.negative))
    func withoutAccessibility() async {
        let rig = CommandRig()
        rig.items = nil
        rig.switchResult = .refused(.noAccessibility)
        rig.connect()
        await rig.settle()
        #expect(await rig.router.perform(.listItems, source: .appleScript) == .failed(.needsAccessibility))
        #expect(await rig.router.perform(.show(.hidden, seconds: 10), source: .url) == .done)
        #expect(
            await rig.router.perform(.switchProfile(.name("Work")), source: .appleScript)
                == .failed(.needsAccessibility))
        #expect(
            await rig.router.perform(.clickItem(name: "wi", secondary: false), source: .appleScript)
                == .failed(.needsAccessibility))
        #expect(rig.calls == ["show hidden 10", "profile work automation"])
        #expect(CommandFailure.needsAccessibility.scriptErrorNumber == -10000)
    }

    @Test("Q3: list items gives the names Quick Search lists, left to right")
    func listItems() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        #expect(await rig.router.perform(.listItems, source: .appleScript) == .items(["Wi-Fi", "Bluetooth", "Slack"]))
        #expect(rig.events.last?.logLine == "Command listItems from appleScript: 3 items")
    }

    @Test("R5.b: a click on Slack is logged by kind, source and result, never by the name", .tags(.negative))
    func logHasNoName() async {
        let rig = CommandRig()
        rig.clickResult = .failed(.noRoom)
        rig.connect()
        await rig.settle()
        let result = await rig.router.perform(.clickItem(name: "Slack", secondary: false), source: .shortcuts)
        #expect(result == .failed(.clickRefused(.noRoom)))
        #expect(rig.events.map(\.logLine) == ["Command clickItem from shortcuts: click-refused no-room"])
        #expect(rig.events.allSatisfy { !$0.logLine.contains("Slack") && !$0.logLine.contains("slack") })
    }

    @Test(
        "R5: a refused Focus Mode is a failure with its reason in the result and the log, never done", .tags(.negative))
    func refusedFocus() async throws {
        let rig = CommandRig()
        rig.focusRefusal = .noAccessibility
        rig.connect()
        await rig.settle()
        let link = try #require(URL(string: "nookbar://focus"))
        #expect(await rig.router.open(link) == .failed(.needsAccessibility))
        #expect(rig.events.last?.logLine == "Command focus from url: needs-accessibility")
        rig.focusRefusal = .temporaryItems
        #expect(
            await rig.router.perform(.toggleFocusMode, source: .appleScript)
                == .failed(.switchRefused(.temporaryItems)))
        #expect(rig.events.last?.logLine == "Command focus from appleScript: switch-refused temporary-items")
    }

    @Test("R5.e: a refused switch reports its reason; an accepted one is done at once")
    func refusedSwitch() async {
        let rig = CommandRig()
        rig.switchResult = .refused(.temporaryItems)
        rig.connect()
        await rig.settle()
        let result = await rig.router.perform(.switchProfile(.name("Work")), source: .appleScript)
        #expect(result == .failed(.switchRefused(.temporaryItems)))
        #expect(CommandFailure.switchRefused(.temporaryItems).scriptErrorNumber == -10000)
    }

    @Test(
        "R6.c: an item entity whose item is gone fails and clicks nothing; one still listed is clicked",
        .tags(.negative))
    func clickByKey() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        let gone = FakeArrangeBar.key("gone")
        #expect(
            await rig.router.perform(.clickItemKey(gone, secondary: false), source: .shortcuts)
                == .failed(.notFound(.item)))
        #expect(rig.calls.isEmpty)
        let bluetooth = FakeArrangeBar.key("bt")
        #expect(await rig.router.perform(.clickItemKey(bluetooth, secondary: true), source: .shortcuts) == .done)
        #expect(rig.calls == ["click \(bluetooth.text) right"])
    }

    @Test("R5.a: commands before NookBar is ready wait, then run once each, in order, each caller with its result")
    func heldUntilReady() async throws {
        let rig = CommandRig()
        let link = try #require(URL(string: "nookbar://settings"))
        let settings = Task { await rig.router.open(link) }
        await rig.settle()
        let toggle = Task { await rig.router.perform(.toggle(.hidden), source: .appleScript) }
        await rig.settle()
        #expect(rig.calls.isEmpty)
        #expect(rig.events == [.held(.settings, from: .url), .held(.toggle, from: .appleScript)])
        #expect(!rig.router.isReady)
        rig.connect()
        #expect(await settings.value == .done)
        #expect(await toggle.value == .done)
        #expect(rig.calls == ["settings general", "toggle hidden"])
        await rig.settle()
        #expect(rig.router.isReady)
    }

    @Test("R5.d: beyond 16 waiting commands, the rest end at once as not ready and are logged", .tags(.negative))
    func dropped() async {
        let rig = CommandRig()
        var tasks: [Task<CommandResult, Never>] = []
        // Twenty different commands: shows of 1 to 20 seconds, so that the order and each caller's result show.
        for seconds in 1...20 {
            tasks.append(Task { await rig.router.perform(.show(.hidden, seconds: seconds), source: .appleScript) })
            await rig.settle()
        }
        var early: [CommandResult] = []
        for task in tasks.suffix(4) {
            early.append(await task.value)
        }
        #expect(early == Array(repeating: .failed(.notReady), count: 4))
        #expect(rig.calls.isEmpty)
        #expect(rig.events.filter { $0 == .dropped(.show, from: .appleScript) }.count == 4)
        #expect(CommandFailure.notReady.scriptErrorNumber == -10000)
        rig.connect()
        var results: [CommandResult] = []
        for task in tasks.prefix(16) {
            results.append(await task.value)
        }
        #expect(results == Array(repeating: .done, count: 16))
        #expect(rig.calls == (1...16).map { "show hidden \($0)" })
    }

    @Test("the router keeps a show between 1 and 3600 seconds, whatever its caller asked", .tags(.negative))
    func clamped() async {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        await rig.router.perform(.show(.hidden, seconds: 0), source: .appleScript)
        await rig.router.perform(.show(.alwaysHidden, seconds: 5000), source: .shortcuts)
        #expect(rig.calls == ["show hidden 1", "show always-hidden 3600"])
    }

    @Test("R8.a: Settings › Rules' Run goes through the router with the source settings, which asks as Settings")
    func settingsRun() async throws {
        let rig = CommandRig()
        rig.connect()
        await rig.settle()
        await rig.router.open(try #require(URL(string: "nookbar://show?zone=hidden&seconds=10")), source: .settings)
        #expect(rig.events.last?.logLine == "Command show from settings: done")
        await rig.router.perform(.switchProfile(.name("Work")), source: .settings)
        await rig.router.perform(.toggleFocusMode, source: .settings)
        #expect(rig.calls == ["show hidden 10", "profile work settings", "focus settings"])
    }
}
