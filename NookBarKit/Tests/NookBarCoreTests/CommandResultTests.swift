import Foundation
import NookBarCore
import Testing

@Suite("Command results")
struct CommandResultTests {
    @Test("R2.c, Q1: AppleScript ends a command that finds nothing with -1728 and any other failure with -10000")
    func scriptErrorNumbers() {
        #expect(CommandFailure.notFound(.item).scriptErrorNumber == -1728)
        #expect(CommandFailure.notFound(.profile).scriptErrorNumber == -1728)
        #expect(CommandFailure.needsAccessibility.scriptErrorNumber == -10000)
        #expect(CommandFailure.clickRefused(.recording).scriptErrorNumber == -10000)
        #expect(CommandFailure.switchRefused(.temporaryItems).scriptErrorNumber == -10000)
        #expect(CommandFailure.notReady.scriptErrorNumber == -10000)
    }

    @Test(
        "R5.b, INV2: a command's log line names its kind, source and result, never an item or a profile",
        .tags(.negative))
    func logLines() {
        #expect(CommandEvent.ran(.toggle, from: .url, result: .done).logLine == "Command toggle from url: done")
        #expect(
            CommandEvent.ran(.clickItem, from: .appleScript, result: .failed(.notFound(.item))).logLine
                == "Command clickItem from appleScript: no-such-item")
        #expect(
            CommandEvent.ran(.listItems, from: .appleScript, result: .items(["Slack", "Wi-Fi"])).logLine
                == "Command listItems from appleScript: 2 items")
        #expect(
            CommandEvent.ran(.profile, from: .shortcuts, result: .failed(.switchRefused(.temporaryItems))).logLine
                == "Command profile from shortcuts: switch-refused temporary-items")
        #expect(
            CommandEvent.ran(.clickItem, from: .url, result: .failed(.clickRefused(.noRoom))).logLine
                == "Command clickItem from url: click-refused no-room")
        #expect(CommandEvent.ignored(from: .url).logLine == "Command ignored from url: not a link NookBar handles")
        #expect(
            CommandEvent.held(.settings, from: .url).logLine == "Command settings from url: held until NookBar is ready"
        )
        #expect(
            CommandEvent.dropped(.hide, from: .appleScript).logLine
                == "Command hide from appleScript: dropped, NookBar is not ready")
        let line = CommandEvent.ran(.listItems, from: .appleScript, result: .items(["Slack"])).logLine
        #expect(!line.contains("Slack"))
    }

    @Test("R5.d: the queue keeps 16 commands in order and keeps none beyond", .tags(.negative))
    func queue() {
        var queue = CommandQueue<Int>()
        var kept: [Bool] = []
        for number in 1...20 {
            kept.append(queue.hold(number))
        }
        #expect(kept == Array(repeating: true, count: 16) + Array(repeating: false, count: 4))
        let first = queue.drain()
        let second = queue.drain()
        let room = queue.hold(21)
        #expect(first == Array(1...16))
        #expect(second.isEmpty)
        #expect(room)
    }

    @Test("R8: Settings › Rules' Run has a source of its own; a click by an item's key is a click item")
    func sourcesAndKinds() throws {
        #expect(CommandSource.settings.rawValue == "settings")
        let key = try #require(ItemKey(text: "com.example.wifi"))
        #expect(Command.clickItemKey(key, secondary: false).kind == .clickItem)
    }
}
