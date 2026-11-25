#if DEBUG
    import AppKit
    import ApplicationServices
    import CoreGraphics
    import NookBarPlatform
    import os

    /// `make probes` (Debug builds only, SPEC-FURL-2026-11-03-003): started with `-NookBarProbeFolder <folder>`,
    /// NookBar measures the S0 gates of `docs/specs/nookbar-v1.md` on this Mac and writes one result per gate into the
    /// folder, then quits. `scripts/probes.sh` opens it through Launch Services, so that macOS checks NookBar's own
    /// permissions. The argument has 16 bytes or more, so that `make sign-check CONFIG=Release` would see it in an
    /// optimized build (SPEC-FURL-2026-11-09-003).
    ///
    /// It asks macOS for nothing: the permission checks here never show a prompt, and a run without Accessibility or
    /// Screen Recording stops before it creates a status item. Only `-NookBarProbeGrants YES` (`make probe-grants`, the
    /// owner's) shows the two prompts.
    enum NookBarProbes {
        static let folder = UserDefaults.standard.string(forKey: "NookBarProbeFolder")
        static let isHelper = UserDefaults.standard.bool(forKey: "NookBarProbeHelper")
        static let asksForGrants = UserDefaults.standard.bool(forKey: "NookBarProbeGrants")

        /// Whether this launch is a probe run, its helper or the grants prompt; none of them is a normal NookBar.
        static var isRequested: Bool { folder != nil || isHelper || asksForGrants }

        private static let preflightOnly = UserDefaults.standard.bool(forKey: "NookBarProbePreflightOnly")
        /// `PROBE=G1,G2` in make; the script passes every gate's name when PROBE is empty.
        private static let selection = (UserDefaults.standard.string(forKey: "NookBarProbeOnly") ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        /// The probes by name. Each gets the run, registers what it must undo there, and returns its result; the run
        /// undoes it before the next probe and writes the result. `restore` is not a probe: every run reads other apps'
        /// items before and after (R4). `G6-activate` (D7), `G8-press` (T21), `G10` (SPEC-FURL-2026-11-09-002), `G11`
        /// (SPEC-FURL-2026-11-19-005), `G12` (SPEC-FURL-2026-11-21-002), and `G13` and `G13-lg`
        /// (SPEC-FURL-2026-11-24-003) run only when they are named, while the owner watches, presses, brings other apps
        /// to the front, keeps both menu bars in view (G11, G13) or keeps hands off for G12's 60 cycles.
        private static let probes: [String: (ProbeRun) async -> ProbeResult] = [
            "G1": ReadingProbes.dividerLength,
            "G2": ItemProbes.drag,
            "G3": ReadingProbes.accessibility,
            "G4": ItemProbes.menuSignals,
            "G5": ItemProbes.helperKill,
            "G6": ConcealerProbe.inspect,
            "G6-activate": ConcealerProbe.activate,
            "G7": ReadingProbes.capture,
            "G8": SystemProbes.hotKey,
            "G8-press": SystemProbes.hotKeyByHand,
            "G9": SystemProbes.monitorsAndOverlay,
            "G10": RoomProbes.layout,
            "G11": PairProbes.pairs,
            "G12": GapProbes.hideWhileShown,
            "G13": FillerProbes.filler,
            "G13-lg": FillerProbes.widestOnly,
            "G14": MarginProbes.trimWhileShown,
        ]

        static func run() async {
            if isHelper { await ProbeHelper.run() }
            if asksForGrants { await askForGrants() }
            guard let folder else { exit(2) }
            let output = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let grants = Grants.current
            grants.write(into: output)
            if preflightOnly { exit(0) }
            if selection == ["guard"] {
                try? ProbeGuard.selfTest().write(into: output)
                exit(0)
            }

            // G11 alone may start with another display in use, whose menu bar then holds the items.
            let barShown = selection == ["G11"] ? grants.anyMenuBarShown : grants.mainMenuBarShown
            guard grants.accessibility, grants.screenRecording, barShown == true else {
                NookBarLog.app.notice(
                    "Probes: Accessibility, Screen Recording or the main display's menu bar is missing; measuring nothing"
                )
                exit(2)
            }
            // A helper that dies, as G5 makes it, must not take the probe with it on the next write to its pipe.
            signal(SIGPIPE, SIG_IGN)
            let run = ProbeRun(folder: output)
            let before = ProbeMenuBar.items()
            var failed = false
            var summary: [String] = []
            for name in selection where name != "restore" {
                guard let probe = probes[name] else {
                    summary.append("\(name) no probe")
                    failed = true
                    continue
                }
                let result = await probe(run)
                // Each probe's items, helper, windows and monitors go before the next probe looks at the menu bar.
                run.cleanUp()
                try? await Task.sleep(for: .seconds(1))
                do {
                    try result.write(into: output)
                    summary.append("\(name) \(result.verdict.rawValue) \(result.reason)")
                } catch {
                    summary.append("\(name) unwritten")
                    failed = true
                }
            }

            run.cleanUp()
            let added = run.removeAddedKeys()
            // The menu bar can take over a second to settle after an item goes away, so the run ends once every other
            // item is back, or after 30 s.
            var restore = ProbeResult(name: "restore", verdict: .error, reason: "not read")
            let settling = Date()
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(500))
                let leftovers = ProbeMenuBar.nookBarItems()
                restore = ProbeRestore.result(
                    before: before, after: ProbeMenuBar.items(), nookBarItemsAfter: leftovers.count,
                    ownItemsAfter: run.ownItems.count, addedKeys: added)
                if restore.verdict != .no { break }
            }
            restore.measurements["settledAfterSeconds"] = Date().timeIntervalSince(settling)
            try? restore.write(into: output)
            summary.append("restore \(restore.verdict.rawValue) \(restore.reason)")
            failed = failed || restore.verdict != .yes
            try? Data((summary.joined(separator: "\n") + "\n").utf8).write(to: output.appending(path: "summary.txt"))
            exit(failed ? 1 : 0)
        }

        /// `make probe-grants`: asks macOS for both permissions, then waits up to two minutes for the owner to turn
        /// Accessibility on in System Settings. Screen Recording applies only from the next launch.
        private static func askForGrants() async -> Never {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            let accessibility = AXIsProcessTrustedWithOptions(options)
            let screenRecording = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
            print(
                "probe-grants: Accessibility \(accessibility ? "on" : "asked"), Screen Recording \(screenRecording ? "on" : "asked")"
            )
            for _ in 0..<120 where !AXIsProcessTrusted() {
                try? await Task.sleep(for: .seconds(1))
            }
            print("probe-grants: Accessibility \(AXIsProcessTrusted() ? "on" : "still off")")
            exit(0)
        }
    }

    /// The permissions the probes need, read with calls that never prompt (INV2), and whether the main display's menu
    /// bar is shown: a full-screen app there hides it, and Accessibility then lists no item (R1).
    private struct Grants {
        let accessibility: Bool
        let screenRecording: Bool
        let postEvents: Bool
        let listenEvents: Bool
        /// Whether the main display's menu bar is on screen with another app's item on it; nil without Accessibility or
        /// Screen Recording. A full-screen video takes the Window Server's Menubar window of that display off screen
        /// while Accessibility keeps listing the items, so both count (T20).
        let mainMenuBarShown: Bool?
        /// The same, with another app's item on any display's menu bar: G11 may start with another display in use,
        /// where Accessibility then lists the items (SPEC-FURL-2026-11-19-005, run 4).
        let anyMenuBarShown: Bool?

        static var current: Grants {
            let accessibility = AXIsProcessTrusted()
            let screenRecording = CGPreflightScreenCaptureAccess()
            let mainBar = ProbeGuard.menuBars.first
            let bars = ProbeGuard.menuBars
            let readings = accessibility && screenRecording ? ProbeMenuBar.items() : []
            let menubarShown = accessibility && screenRecording && mainMenubarWindowShown()
            return Grants(
                accessibility: accessibility,
                screenRecording: screenRecording,
                postEvents: CGPreflightPostEventAccess(),
                listenEvents: CGPreflightListenEventAccess(),
                mainMenuBarShown: accessibility && screenRecording
                    ? menubarShown
                        && readings.contains { item in
                            item.frame.map { mainBar?.contains(CGPoint(x: $0.midX, y: $0.midY)) ?? false } ?? false
                        } : nil,
                anyMenuBarShown: accessibility && screenRecording
                    ? menubarShown
                        && readings.contains { item in
                            item.frame.map { frame in
                                bars.contains { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
                            } ?? false
                        } : nil
            )
        }

        /// Whether the Window Server's Menubar window of the main display is on screen; window names need Screen
        /// Recording.
        private static func mainMenubarWindowShown() -> Bool {
            let display = CGDisplayBounds(CGMainDisplayID())
            let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
            return windows.contains { window in
                guard window[kCGWindowOwnerName as String] as? String == "Window Server",
                    window[kCGWindowName as String] as? String == "Menubar",
                    let box = window[kCGWindowBounds as String] as? [String: Double]
                else { return false }
                return abs((box["X"] ?? -1) - display.minX) <= 1 && abs((box["Y"] ?? -1) - display.minY) <= 1
                    && abs((box["Width"] ?? 0) - display.width) <= 1
            }
        }

        func write(into folder: URL) {
            let document: [String: Any] = [
                "accessibility": accessibility,
                "screenRecording": screenRecording,
                "postEvents": postEvents,
                "listenEvents": listenEvents,
                "mainMenuBarShown": mainMenuBarShown ?? NSNull(),
                "anyMenuBarShown": anyMenuBarShown ?? NSNull(),
                "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            ]
            guard
                let data = try? JSONSerialization.data(
                    withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
            else { return }
            try? data.write(to: folder.appending(path: "preflight.json"), options: .atomic)
        }
    }
#endif
