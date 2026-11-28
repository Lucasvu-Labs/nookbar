#if DEBUG
    import AppKit
    import Carbon.HIToolbox
    import NookBarCore
    import NookBarPlatform
    import NookBarUI
    import os

    /// `make smoke` (SEARCH-08, SEARCH-11; R7 and R9 of slice 7; Debug only): `-NookBarHotkeyBench <n>` sends n
    /// synthetic `kEventHotKeyPressed` events for Quick Search, then n for Show or Hide Hidden Items, to NookBar's own
    /// event target, which runs the handler a real press runs, and logs each action's latency. No key leaves the
    /// process: only `EventDragger` posts events. Quick Search gets `-NookBarLogCanary`'s value as its query once, which
    /// no log line may hold. `-NookBarHotkeyBench profiles` instead presses, once each, every profile's shortcut and
    /// Focus Mode's, as `settings.json` holds them (step 17 of `make smoke`, slice 8).
    @MainActor
    enum HotkeyBench {
        /// The bench's own shortcut for Show or Hide Hidden Items, ⌃⌥⇧⌘F19, held in memory and never saved.
        static let hiddenCombo = KeyCombo(keyCode: 80, modifiers: [.command, .control, .option, .shift])

        private static var started = false

        /// Starts the bench once, a second after the launch's scan ended, so that the zones' restore is over.
        static func startOnce(shortcuts: ShortcutsController, quickSearch: QuickSearchController) {
            guard !started, let value = UserDefaults.standard.string(forKey: "NookBarHotkeyBench") else { return }
            if value == "profiles" {
                started = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    await runProfiles(shortcuts: shortcuts)
                }
                return
            }
            guard let presses = Int(value), presses > 0 else { return }
            started = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                await run(presses: presses, shortcuts: shortcuts, quickSearch: quickSearch)
            }
        }

        /// One press of each profile's shortcut, then of Focus Mode's, half a second apart, each through the handler a
        /// real press runs; the log names actions by case only (SEARCH-11).
        private static func runProfiles(shortcuts: ShortcutsController) async {
            NookBarLog.shortcuts.notice("Profile bench started")
            var pressed = 0
            let actions = shortcuts.bindings.profiles.map { ShortcutAction.profile($0.id) } + [.focusMode]
            for action in actions {
                guard let id = shortcuts.hotkeyID(for: action) else {
                    let actionName = action.logName
                    NookBarLog.shortcuts.error("Profile bench: \(actionName, privacy: .public) has no working shortcut")
                    continue
                }
                send(id)
                pressed += 1
                try? await Task.sleep(for: .milliseconds(500))
            }
            NookBarLog.shortcuts.notice("Profile bench finished: \(pressed) presses")
        }

        private static func run(presses: Int, shortcuts: ShortcutsController, quickSearch: QuickSearchController) async
        {
            NookBarLog.shortcuts.notice("Hotkey bench started: \(presses) presses per action")
            shortcuts.resetLatency()
            let canary = UserDefaults.standard.string(forKey: "NookBarLogCanary")
            // Quick Search: the event opens it, it closes without one 100 ms later, and the next event comes 200 ms on,
            // once the 0.12 s fade of its closing ended, so that every press opens a closed panel (R8 of
            // SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-26-007).
            if let id = shortcuts.hotkeyID(for: .quickSearch) {
                for index in 0..<presses {
                    send(id)
                    try? await Task.sleep(for: .milliseconds(100))
                    if index == 0 {
                        // A key panel that does not activate makes `NSApp.isActive` true while another app stays
                        // frontmost (2026-11-09), so the frontmost app is what says nothing was activated (R1.a).
                        let key = quickSearch.isKey
                        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
                        NookBarLog.shortcuts.notice(
                            "Quick Search opened as the key window: \(key), NookBar frontmost: \(frontmost)")
                        if let canary {
                            quickSearch.setQuery(canary)
                        }
                    }
                    quickSearch.close(.shortcut)
                    try? await Task.sleep(for: .milliseconds(200))
                }
            } else {
                NookBarLog.shortcuts.error("Hotkey bench: Quick Search has no working shortcut")
            }
            // Show or Hide Hidden Items under the bench's own keys, every 600 ms so that each change ends (R7.b).
            if let id = shortcuts.bindForBench(hiddenCombo, to: .toggleHidden) {
                for _ in 0..<presses {
                    send(id)
                    try? await Task.sleep(for: .milliseconds(600))
                }
            } else {
                NookBarLog.shortcuts.error("Hotkey bench: macOS refused the bench's shortcut for Hidden")
            }
            for latencyLine in shortcuts.latencyLines(label: "Shortcut latency (bench)") {
                NookBarLog.shortcuts.notice("\(latencyLine, privacy: .public)")
            }
            NookBarLog.shortcuts.notice("Hotkey bench finished")
        }

        /// One `kEventHotKeyPressed` with the hotkey `id`, stamped now, sent to NookBar's own event target.
        private static func send(_ id: UInt32) {
            var event: EventRef?
            guard
                CreateEvent(
                    nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(),
                    EventAttributes(kEventAttributeNone), &event) == noErr, let event
            else { return }
            defer { ReleaseEvent(event) }
            var hotkey = EventHotKeyID(signature: CarbonHotkeys.signature, id: id)
            SetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                MemoryLayout<EventHotKeyID>.size, &hotkey)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        }
    }
#endif
