#if DEBUG
    import AppKit
    import Foundation

    /// The helper process of `make probes`: the same Debug executable, started by the probe with
    /// `-NookBarSecondCopy YES -NookBarProbeHelper YES`. Its status items stand in for another app's items, so that the
    /// probes never touch a real app's items (SPEC-FURL-2026-11-03-003 Q2). It reads one command per line on stdin and
    /// answers each with one JSON line on stdout:
    ///
    ///     item <name>               adds an item titled <name> with a one-entry menu
    ///     blueitem <name>           the same, drawn as a blue square instead of the title
    ///     divider <name> <length>   adds an item of that length
    ///     length <name> <length>    sets an item's length; the answer carries the length AppKit kept
    ///     remove <name>             removes an item
    ///     closemenu <name>          closes the item's menu if it is open
    ///     quit                      removes every item and exits; so does the end of stdin
    enum ProbeHelper {
        private static var items: [String: NSStatusItem] = [:]

        static func run() async -> Never {
            let input = LineStream(reading: FileHandle.standardInput)
            reply(["ready": true, "pid": Int(getpid())])
            for await line in input.lines {
                let words = line.split(separator: " ").map(String.init)
                guard let command = words.first else { continue }
                if command == "quit" { break }
                reply(handle(command, Array(words.dropFirst())))
            }
            for item in items.values { NSStatusBar.system.removeStatusItem(item) }
            exit(0)
        }

        private static func handle(_ command: String, _ arguments: [String]) -> [String: Any] {
            switch (command, arguments.count) {
            case ("item", 1), ("blueitem", 1):
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.title = arguments[0]
                if command == "blueitem" {
                    item.button?.title = ""
                    item.button?.image = square(NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
                }
                item.button?.setAccessibilityIdentifier("nookbar.probe.helper." + arguments[0])
                // A name of its own each time, so that AppKit places it as a new item rather than where an earlier
                // item of this process was; the run removes the defaults keys AppKit writes for it (R5).
                item.autosaveName = "nookbar.probe.helper." + arguments[0] + "." + UUID().uuidString.prefix(8)
                let menu = NSMenu()
                menu.addItem(NSMenuItem(title: "Probe helper", action: nil, keyEquivalent: ""))
                item.menu = menu
                items[arguments[0]] = item
                return ["ok": true, "name": arguments[0]]
            case ("divider", 2), ("length", 2):
                guard let length = Double(arguments[1]) else { return ["ok": false, "error": "bad length"] }
                let item = items[arguments[0]] ?? NSStatusBar.system.statusItem(withLength: 1)
                if items[arguments[0]] == nil {
                    item.button?.setAccessibilityIdentifier("nookbar.probe.helper." + arguments[0])
                    item.autosaveName = "nookbar.probe.helper." + arguments[0] + "." + UUID().uuidString.prefix(8)
                    items[arguments[0]] = item
                }
                item.length = length
                return ["ok": true, "name": arguments[0], "length": item.length]
            case ("remove", 1):
                if let item = items.removeValue(forKey: arguments[0]) { NSStatusBar.system.removeStatusItem(item) }
                return ["ok": true, "name": arguments[0]]
            case ("closemenu", 1):
                items[arguments[0]]?.menu?.cancelTracking()
                return ["ok": true, "name": arguments[0]]
            default:
                return ["ok": false, "error": "unknown command " + command]
            }
        }

        /// A 16 pt square of one colour that the menu bar draws as it is, so that a picture shows the item.
        static func square(_ color: NSColor) -> NSImage {
            let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
            image.isTemplate = false
            return image
        }

        private static func reply(_ object: [String: Any]) {
            FileHandle.standardOutput.write(Data((ProbeJSON.line(object) + "\n").utf8))
        }
    }

    /// The probe's side of the helper: starts it, sends commands and waits for each answer.
    @MainActor
    final class ProbeHelperClient {
        enum Failure: Error {
            case noAnswer(String)
        }

        let pid: Int32
        private let process: Process
        private let input: FileHandle
        /// The helper's answers not read yet, in order.
        private var replies: [String] = []
        private var reader: Task<Void, Never>?

        init() throws {
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = ["-NookBarSecondCopy", "YES", "-NookBarProbeHelper", "YES"]
            let stdin = Pipe()
            let stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            try process.run()
            self.process = process
            pid = process.processIdentifier
            input = stdin.fileHandleForWriting
            let answers = LineStream(reading: stdout.fileHandleForReading)
            reader = Task { [weak self] in
                for await line in answers.lines { self?.replies.append(line) }
            }
        }

        /// Waits for the helper's first line, which says it is ready.
        func ready(within seconds: Double = 10) async throws {
            _ = try await nextReply(within: seconds, for: "ready")
        }

        func send(_ command: String, within seconds: Double = 5) async throws -> [String: Any] {
            try input.write(contentsOf: Data((command + "\n").utf8))
            return try await nextReply(within: seconds, for: command)
        }

        /// Asks the helper to quit, then makes sure it has.
        func stop() {
            if process.isRunning { try? input.write(contentsOf: Data("quit\n".utf8)) }
            try? input.close()
            let deadline = Date().addingTimeInterval(3)
            while process.isRunning && Date() < deadline { usleep(50_000) }
            if process.isRunning { kill(pid, SIGKILL) }
            reader?.cancel()
        }

        private func nextReply(within seconds: Double, for command: String) async throws -> [String: Any] {
            let deadline = Date().addingTimeInterval(seconds)
            while replies.isEmpty {
                guard Date() < deadline else { throw Failure.noAnswer(command) }
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard let object = ProbeJSON.object(replies.removeFirst()) else { throw Failure.noAnswer(command) }
            return object
        }
    }
#endif
