import Foundation

/// Reads the repository's Swift sources for the source checks of DIAG-03 and DIAG-05.
enum SourceScan {
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // NookBarPlatformTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // NookBarKit
        .deletingLastPathComponent()

    /// The folders whose code ships in NookBar or its service, Debug-only code included.
    static let folders = ["NookBarKit/Sources", "NookBar", "NookBarScanner"]

    /// Every Swift file in `folders`, as (path from the repository, text).
    static func files() throws -> [(path: String, text: String)] {
        var found: [(path: String, text: String)] = []
        for folder in folders {
            let root = repository.appending(path: folder)
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let path = String(url.path.dropFirst(repository.path.count + 1))
                found.append((path, try String(contentsOf: url, encoding: .utf8)))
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
}
