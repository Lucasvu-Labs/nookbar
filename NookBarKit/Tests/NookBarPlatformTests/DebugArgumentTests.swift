import Foundation
import Testing

/// That `scripts/check-release-bundle.sh`, which `make sign-check CONFIG=Release` runs, can see every argument only
/// Debug and measure builds read or pass (ADR-FURL-2026-11-06-002). An optimized build keeps a string of 15 bytes or
/// fewer inside its code, where `strings` cannot see it, so such a name needs stand-ins the script looks for instead:
/// text of 16 bytes or more in a file that reads it.
@Suite("Debug-only arguments")
struct DebugArgumentTests {
    @Test("the scan finds the arguments code reads or passes, and no other string", .tags(.negative))
    func scanFindsArguments() {
        #expect(
            SourceScan.argumentNames(
                in: """
                    let copy = UserDefaults.standard.bool(forKey: "NookBarX")
                    arguments += ["-NookBarY", "post"]
                    case .icon: "NookBarStatusItem"
                    /// `-NookBarZ YES` in a comment
                    """) == ["NookBarX", "NookBarY"])
        #expect(
            SourceScan.passedArguments(in: "open \"$APP\" --args -NookBarZ YES \"$@\"  # and -NookBarW") == [
                "NookBarZ", "NookBarW",
            ])
    }

    @Test(
        "a name the check cannot see, a stand-in it cannot use and an argument nothing reads are found",
        .tags(.negative))
    func gapsAreFound() throws {
        let check = try #require(
            ReleaseCheck(
                script: """
                    DEBUG_ARGUMENTS='NookBar(Tiny|Short(One|Two)|Long[A-Za-z]*)'
                    STAND_INS=(
                      # A comment.
                      'NookBarShortOne=Short one is read beside it'
                      'NookBarShortTwo=too short'
                      'NookBarGoneName=Nothing reads this name now'
                    )
                    """))
        let sources: [(path: String, text: String)] = [
            (
                "NookBar/A.swift",
                #"a(forKey: "NookBarTiny"); b(forKey: "NookBarLongEnough"); c(forKey: "NookBarMissedLongName")"#
            ),
            ("NookBar/B.swift", #"d(forKey: "NookBarShortOne"); e(forKey: "NookBarShortTwo")  // too short"#),
            // Passes the name without reading it, so its stand-in does not count.
            (
                "NookBar/C.swift",
                #"arguments += ["-NookBarShortOne", "YES"]; log.notice("Short one is read beside it")"#
            ),
        ]
        let scripts: [(path: String, text: String)] = [
            ("scripts/run.sh", "open NookBar.app --args -NookBarLongEnough YES -NookBarGhostArgument YES")
        ]
        #expect(
            check.gaps(sources: sources, scripts: scripts) == [
                "NookBarGhostArgument: scripts/run.sh passes it, but no code reads or passes it",
                "NookBarGoneName: STAND_INS lists it, but no code reads or passes it",
                "NookBarMissedLongName: DEBUG_ARGUMENTS does not match it",
                #"NookBarShortOne: no file that reads it holds its stand-in "Short one is read beside it""#,
                #"NookBarShortTwo: its stand-in "too short" has 9 bytes, not 16 or more"#,
                "NookBarTiny: 11 bytes, and STAND_INS gives it no stand-in",
            ])
    }

    @Test("every argument only Debug and measure builds read or pass is one the Release check can see")
    func everyArgumentIsSeen() throws {
        let check = try #require(ReleaseCheck(script: String(contentsOf: ReleaseCheck.script, encoding: .utf8)))
        let sources = try SourceScan.files()
        let names = Set(sources.flatMap { SourceScan.argumentNames(in: $0.text) })
        #expect(names.isSuperset(of: ["NookBarDataFolder", "NookBarDrags", "NookBarProbeFolder"]))
        let gaps = check.gaps(sources: sources, scripts: try SourceScan.scriptFiles())
        #expect(gaps.isEmpty, "scripts/check-release-bundle.sh cannot see:\n\(gaps.joined(separator: "\n"))")
    }
}

/// What `scripts/check-release-bundle.sh` looks for: the names its `DEBUG_ARGUMENTS` matches, and the stand-ins its
/// `STAND_INS` gives the names an optimized build hides.
struct ReleaseCheck {
    static let script = SourceScan.repository.appending(path: "scripts/check-release-bundle.sh")

    /// Swift keeps a string of this many UTF-8 bytes or fewer inside the code of an optimized build, as a small
    /// string, where `strings` cannot see it; a longer one lands in `__cstring`.
    static let longestHiddenName = 15

    let debugArguments: Regex<AnyRegexOutput>
    let standIns: [String: [String]]

    /// Reads the `DEBUG_ARGUMENTS='…'` line and the `'name=text|text'` lines of the `STAND_INS=(…)` block; nil without
    /// a pattern that compiles.
    init?(script: String) {
        let lines = script.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let prefix = "DEBUG_ARGUMENTS='"
        guard let line = lines.first(where: { $0.hasPrefix(prefix) && $0.hasSuffix("'") }),
            let pattern = try? Regex(String(line.dropFirst(prefix.count).dropLast()))
        else { return nil }
        debugArguments = pattern
        var standIns: [String: [String]] = [:]
        if let start = lines.firstIndex(of: "STAND_INS=(") {
            for entry in lines[(start + 1)...].prefix(while: { $0 != ")" }) where entry.hasPrefix("'") {
                let parts = entry.dropFirst().dropLast().split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    standIns[String(parts[0])] = parts[1].split(separator: "|").map(String.init)
                }
            }
        }
        self.standIns = standIns
    }

    /// What the check would miss, one sorted line each: an argument `sources` read or pass that `DEBUG_ARGUMENTS`
    /// does not match, or of 15 bytes or fewer without stand-ins; a stand-in of 15 bytes or fewer, or in no file that
    /// reads its name; a `STAND_INS` name no code reads or passes; and an argument `scripts` pass that no code reads or
    /// passes.
    func gaps(sources: [(path: String, text: String)], scripts: [(path: String, text: String)]) -> [String] {
        // Every name some code reads or passes on, and the files that read each one. A stand-in counts only in a file
        // that reads the name: code that only passes it on, as Restart Now does, can be compiled where the read is not.
        let names = Set(sources.flatMap { SourceScan.argumentNames(in: $0.text) })
        var readers: [String: [String]] = [:]
        for source in sources {
            for name in Set(SourceScan.readArgumentNames(in: source.text)) {
                readers[name, default: []].append(source.text)
            }
        }
        var gaps: [String] = []
        for name in names {
            if name.wholeMatch(of: debugArguments) == nil {
                gaps.append("\(name): DEBUG_ARGUMENTS does not match it")
            }
            let bytes = name.utf8.count
            guard bytes <= Self.longestHiddenName else { continue }
            let stand = standIns[name] ?? []
            if stand.isEmpty {
                gaps.append("\(name): \(bytes) bytes, and STAND_INS gives it no stand-in")
            }
            for text in stand {
                if text.utf8.count <= Self.longestHiddenName {
                    gaps.append(#"\#(name): its stand-in "\#(text)" has \#(text.utf8.count) bytes, not 16 or more"#)
                } else if !(readers[name] ?? []).contains(where: { $0.contains(text) }) {
                    gaps.append(#"\#(name): no file that reads it holds its stand-in "\#(text)""#)
                }
            }
        }
        for name in standIns.keys where !names.contains(name) {
            gaps.append("\(name): STAND_INS lists it, but no code reads or passes it")
        }
        for script in scripts {
            for name in Set(SourceScan.passedArguments(in: script.text)) where !names.contains(name) {
                gaps.append("\(name): \(script.path) passes it, but no code reads or passes it")
            }
        }
        return gaps.sorted()
    }
}
