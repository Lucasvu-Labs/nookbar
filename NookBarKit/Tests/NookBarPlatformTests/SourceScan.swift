import Foundation

/// Reads the repository's Swift sources and scripts for the source checks of DIAG-03, DIAG-05 and the Release check.
enum SourceScan {
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // NookBarPlatformTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // NookBarKit
        .deletingLastPathComponent()

    /// The folders whose code ships in NookBar or its service, Debug-only code included.
    static let folders = ["NookBarKit/Sources", "NookBar", "NookBarScanner"]

    /// Every Swift file in `folders` of `repository`, as (path from the repository, text). The enumerator by path gives
    /// each file's path from its folder as written; the one by URL answers with symbolic links resolved, so that a
    /// checkout under `/tmp` cut its paths at the wrong place (SPEC-FURL-2026-11-13-004 R3).
    static func files(in repository: URL = repository, folders: [String] = folders) throws -> [(
        path: String, text: String
    )] {
        var found: [(path: String, text: String)] = []
        for folder in folders {
            let root = repository.appending(path: folder)
            guard let enumerator = FileManager.default.enumerator(atPath: root.path) else { continue }
            for case let relative as String in enumerator where relative.hasSuffix(".swift") {
                let url = root.appending(path: relative)
                found.append((folder + "/" + relative, try String(contentsOf: url, encoding: .utf8)))
            }
        }
        return found
    }

    /// The expressions `text` logs with `privacy: .public`, with their line numbers.
    static func publicInterpolations(in text: String) -> [(line: Int, expression: String)] {
        text.matches(of: /,\s*privacy:\s*\.public\b/).compactMap { match in
            // Back from the comma to the `\(` that opens the interpolation, on the same line.
            var index = match.range.lowerBound
            var depth = 0
            while index > text.startIndex {
                index = text.index(before: index)
                switch text[index] {
                case ")": depth += 1
                case "\n": return nil
                case "(" where depth > 0: depth -= 1
                case "(":
                    guard index > text.startIndex, text[text.index(before: index)] == "\\" else { return nil }
                    let expression = text[text.index(after: index)..<match.range.lowerBound]
                    let line = text[..<index].count { $0 == "\n" } + 1
                    return (line, expression.trimmingCharacters(in: .whitespaces))
                default: break
                }
            }
            return nil
        }
    }

    /// S0's probes (SPEC-FURL-2026-11-03-003): Debug only, never in a Release build. They ask for Accessibility and
    /// Screen Recording only through the owner's `make probe-grants`, and G8 and G9 measured with an event tap.
    static let debugProbes = "NookBar/Probes/"

    /// The Swift files whose code can ship: `files()` without S0's Debug-only probes.
    static func shippedFiles() throws -> [(path: String, text: String)] {
        try files().filter { !$0.path.hasPrefix(debugProbes) }
    }

    /// What would need Input Monitoring (PERM-06): an event tap, a HID manager, or a global monitor whose mask names a
    /// key event, which macOS gives only to a trusted process (NSEvent.h). A mask held in a variable is not seen.
    static func inputMonitoring(in text: String) -> [String] {
        var found = ["CGEventTapCreate", "CGEvent.tapCreate", "IOHIDManager"].filter(text.contains)
        let keyMonitors = text.matches(of: /addGlobalMonitorForEvents\(\s*matching:([^)]*)\)/).filter { match in
            [".keyDown", ".keyUp", ".flagsChanged"].contains(where: match.1.contains)
        }
        if !keyMonitors.isEmpty {
            found.append("a global monitor for key events")
        }
        return found
    }

    /// The one folder whose code may call Accessibility on another app: NookBarScanning, which NookBarScanner alone
    /// links (SCAN-01, ADR-FURL-2026-11-10-003).
    static let scannerModule = "NookBarKit/Sources/NookBarScanning/"

    /// What reads another app through Accessibility.
    static let accessibilityReadTokens = [
        "AXUIElementCreateApplication", "AXUIElementCopyAttributeValue", "AXUIElementCopyMultipleAttributeValues",
        "AXUIElementSetMessagingTimeout", "kAXExtrasMenuBarAttribute",
    ]

    /// What presses, changes or sends events to another app's items, or posts an event (INV2). The Swift spellings
    /// of CGEvent's initializers and posts are listed rather than `CGEvent`, which `kCGEventSourceUserData` holds.
    static let actionTokens =
        [
            "AXUIElementPerformAction", "AXUIElementSetAttributeValue", "AXUIElementPostKeyboardEvent", "CGEvent(",
            "CGEventCreate", "CGEventPost", ".post(tap:", "postToPid",
        ] + actionNames

    /// Accessibility's actions, by their constants and their strings, so that the one action allowed is pinned
    /// (ADR-FURL-2026-11-10-003).
    static let actionNames = [
        "kAXPressAction", "kAXShowMenuAction", "kAXPickAction", "kAXCancelAction", "kAXConfirmAction",
        "kAXIncrementAction", "kAXDecrementAction", "kAXRaiseAction", "kAXShowAlternateUIAction",
        "kAXShowDefaultUIAction", "\"AXPress\"", "\"AXShowMenu\"", "\"AXPick\"", "\"AXCancel\"", "\"AXConfirm\"",
        "\"AXIncrement\"", "\"AXDecrement\"", "\"AXRaise\"", "\"AXShowAlternateUI\"", "\"AXShowDefaultUI\"",
    ]

    /// The Accessibility reads `text` names, in the order of `accessibilityReadTokens`.
    static func accessibilityReads(in text: String) -> [String] {
        accessibilityReadTokens.filter(text.contains)
    }

    /// The actions on other apps and the event posts `text` names, in the order of `actionTokens`.
    static func actions(in text: String) -> [String] {
        actionTokens.filter(text.contains)
    }

    /// The one file of the shipped code that may create and post events: NookBar's ⌘-drags (HIDE-29,
    /// ADR-FURL-2026-11-08-003).
    static let eventAdapter = "NookBarKit/Sources/NookBarPlatform/EventDragger.swift"

    /// What creates or posts an event; the rest of `actionTokens` presses or changes another app's element.
    static let eventTokens = ["CGEvent(", "CGEventCreate", "CGEventPost", ".post(tap:", "postToPid"]

    /// Each action `files` name where it may not be: an event created or posted outside `eventAdapter`, or an
    /// Accessibility action anywhere, as "path: token".
    static func misplacedActions(in files: [(path: String, text: String)]) -> [String] {
        files.flatMap { file in
            actions(in: file.text).filter { token in
                !(file.path == eventAdapter && eventTokens.contains(token))
                    && !(file.path == pressAdapter && ["AXUIElementPerformAction", "kAXPressAction"].contains(token))
            }
            .map { "\(file.path): \($0)" }
        }
    }

    /// The one file of the shipped code that presses another app's item: AXPress from NookBarScanner, for a click that
    /// found no room (BAR-15, ADR-FURL-2026-11-10-003).
    static let pressAdapter = "NookBarKit/Sources/NookBarScanning/ItemPress.swift"

    /// The one file of the shipped code that registers global shortcuts (slice 7, R1.d, INV1).
    static let hotkeyAdapter = "NookBarKit/Sources/NookBarPlatform/CarbonHotkeys.swift"

    /// The Debug-only file that may make and send Carbon hotkey events, to NookBar's own event target (slice 7, INV3).
    static let hotkeyBench = "NookBar/HotkeyBench.swift"

    /// What makes or sends a Carbon event.
    static let carbonEventTokens = ["CreateEvent(", "SendEventToEventTarget", "PostEventToQueue"]

    /// Each Carbon event `files` make or send where they may not, as "path: token": anywhere but `hotkeyBench`, there
    /// only inside `#if DEBUG` and only to the app's own target (`GetApplicationEventTarget`).
    static func misplacedCarbonEvents(in files: [(path: String, text: String)]) -> [String] {
        files.flatMap { file -> [String] in
            let found = carbonEventTokens.filter(file.text.contains)
            guard !found.isEmpty else { return [] }
            if file.path == hotkeyBench, debugOnly(file.text, tokens: found),
                file.text.contains("GetApplicationEventTarget()")
            {
                return []
            }
            return found.map { "\(file.path): \($0)" }
        }
    }

    /// Whether every line of `text` that holds one of `tokens` sits between `#if DEBUG` and its `#endif`.
    static func debugOnly(_ text: String, tokens: [String]) -> Bool {
        var inDebug = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if DEBUG") {
                inDebug = true
            } else if trimmed.hasPrefix("#endif") {
                inDebug = false
            } else if !inDebug, tokens.contains(where: line.contains) {
                return false
            }
        }
        return true
    }

    /// The files that call `RegisterEventHotKey`.
    static func hotkeyRegistrations(in files: [(path: String, text: String)]) -> [String] {
        files.filter { $0.text.contains("RegisterEventHotKey(") }.map(\.path)
    }

    /// What asks macOS for leave to post or listen to events: NookBar needs neither prompt, since Accessibility covers
    /// posting and it listens to no event (PERM-01, PERM-06).
    static let eventAccessRequests = ["CGRequestPostEventAccess", "CGRequestListenEventAccess"]

    /// What names a network API: a connection, a socket, a URL loading system or a web view.
    static let networkTokens = [
        "URLSession", "NSURLConnection", "URLRequest", "import Network", "NWConnection", "NWListener", "NWBrowser",
        "NWPathMonitor", "CFSocket", "CFStreamCreatePairWithSocketToHost", "getaddrinfo", "AF_INET", "import WebKit",
        "WKWebView", "import CFNetwork",
    ]

    /// The network APIs `text` names (DIAG-05), in the order of `networkTokens`.
    static func networkAPIs(in text: String) -> [String] {
        networkTokens.filter(text.contains)
    }

    /// The arguments `text` reads from NookBar's argument domain (`forKey: "NookBar…"`) or passes to another copy
    /// (`"-NookBar…"`), in the order they appear: only Debug and measure builds read any (ADR-FURL-2026-11-06-002).
    static func argumentNames(in text: String) -> [String] {
        text.matches(of: /forKey:\s*"(NookBar[A-Za-z]+)"|"-(NookBar[A-Za-z]+)"/).compactMap { match in
            (match.output.1 ?? match.output.2).map(String.init)
        }
    }

    /// The arguments `text` reads from NookBar's argument domain (`forKey: "NookBar…"`), in order: `argumentNames(in:)`
    /// without the ones it only passes on.
    static func readArgumentNames(in text: String) -> [String] {
        text.matches(of: /forKey:\s*"(NookBar[A-Za-z]+)"/).map { String($0.output.1) }
    }

    /// The arguments a script or the Makefile passes to NookBar (`-NookBar…`), comments included, in order.
    static func passedArguments(in text: String) -> [String] {
        text.matches(of: /-(NookBar[A-Za-z]+)/).map { String($0.output.1) }
    }

    /// `scripts/*.sh` and the Makefile, which start NookBar with its Debug-only arguments, as (path from the
    /// repository, text).
    static func scriptFiles() throws -> [(path: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: repository.appending(path: "scripts").path)
            .filter { $0.hasSuffix(".sh") }.sorted()
        return try (names.map { "scripts/\($0)" } + ["Makefile"]).map { path in
            (path, try String(contentsOf: repository.appending(path: path), encoding: .utf8))
        }
    }
}
