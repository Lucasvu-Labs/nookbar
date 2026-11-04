#if DEBUG
    import AppKit
    import Carbon.HIToolbox
    import CoreGraphics
    import IOKit.hidsystem
    import NookBarCore
    import NookBarPlatform
    import ScreenCaptureKit
    import os

    /// The gates that ask macOS's input and window systems: G8 (a Carbon hotkey) and G9 (event monitors and an overlay
    /// window on the menu bar).
    enum SystemProbes {
        /// G8 (D9): ⌃⌥⇧⌘F19 registered exclusively as a Carbon hotkey, then 30 tagged presses of it, sent only after
        /// RegisterEventHotKey returned noErr for that combination (R3). A first press that the handler misses ends that
        /// way of pressing, so that no further key reaches the frontmost app.
        static func hotKey(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G8", verdict: .error, reason: "")
            let (installed, registered) = registerHotKey(UInt32(kVK_F19), in: run)
            result.measurements = [
                "combination": "⌃⌥⇧⌘F19", "exclusive": true, "installEventHandler": Int(installed),
                "registerEventHotKey": Int(registered),
            ]
            guard installed == noErr, registered == noErr else {
                result.reason =
                    "RegisterEventHotKey returned \(registered) and InstallEventHandler \(installed), so no key was sent"
                return result
            }

            // A press with the modifiers only as flags on F19, and, when the handler misses that, a press with the
            // modifier keys going down and up around F19; the way that reaches the handler sends the other presses.
            let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
            let modifierKeys: [(key: CGKeyCode, flag: CGEventFlags)] = [
                (CGKeyCode(kVK_Control), .maskControl), (CGKeyCode(kVK_Option), .maskAlternate),
                (CGKeyCode(kVK_Shift), .maskShift), (CGKeyCode(kVK_Command), .maskCommand),
            ]
            let ways: [(name: String, press: () throws -> Void)] = [
                ("flags", { try ProbeEvents.key(CGKeyCode(kVK_F19), flags: flags) }),
                ("modifier keys", { try ProbeEvents.chord(CGKeyCode(kVK_F19), modifiers: modifierKeys) }),
            ]
            result.measurements["secureEventInput"] = IsSecureEventInputEnabled()
            // A key event that passes the session tap was not taken as a hotkey; a system-defined event that reaches
            // NookBar without its handler running was taken as one but not handed to Carbon.
            let tap = CGPreflightListenEventAccess() ? ProbeEventTap(types: [.keyDown, .keyUp, .flagsChanged]) : nil
            run.onCleanup { tap?.stop() }
            var systemDefined: [Int] = []
            let monitor = NSEvent.addLocalMonitorForEvents(matching: [.systemDefined]) { event in
                systemDefined.append(Int(event.subtype.rawValue))
                return event
            }
            defer { monitor.map(NSEvent.removeMonitor) }
            var firstPressEvents: [String: [String: Int]] = [:]
            var delays: [Double] = []
            var sent = 0
            var firstPresses: [String: Bool] = [:]
            var working: String?
            do {
                for way in ways where working == nil {
                    for press in 1...30 {
                        let count = HotKeyPresses.times.count
                        if press == 1 { tap?.reset() }
                        let posted = Date()
                        try way.press()
                        sent += 1
                        for _ in 0..<200 where HotKeyPresses.times.count == count {
                            try await Task.sleep(for: .milliseconds(5))
                        }
                        let reached = HotKeyPresses.times.count > count
                        if press == 1 {
                            firstPresses[way.name] = reached
                            firstPressEvents[way.name] = [
                                "tapTagged": tap?.tagged ?? -1, "tapUntagged": tap?.untagged ?? -1,
                            ]
                            guard reached else { break }
                            working = way.name
                        }
                        if reached {
                            delays.append(ProbeValues.milliseconds(from: posted, to: HotKeyPresses.times[count]))
                        }
                        try await Task.sleep(for: .milliseconds(30))
                    }
                }
            } catch {
                result.reason = "\(error)"
                return result
            }
            result.measurements["firstPressReached"] = firstPresses
            result.measurements["firstPressEventsAtSessionTap"] = firstPressEvents
            result.measurements["systemDefinedSubtypesReceived"] = systemDefined
            result.measurements["workingWay"] = working ?? NSNull()
            let sorted = delays.sorted()
            func percentile(_ share: Double) -> Any {
                sorted.isEmpty
                    ? NSNull() : sorted[min(sorted.count - 1, Int((share * Double(sorted.count)).rounded(.up)) - 1)]
            }
            result.measurements["pressesSent"] = sent
            result.measurements["handlerRuns"] = HotKeyPresses.times.count
            result.measurements["delayMillisecondsP50"] = percentile(0.5)
            result.measurements["delayMillisecondsP95"] = percentile(0.95)
            if let working, delays.count == 30 {
                result.verdict = .yes
                result.reason = "all 30 tagged presses with \(working) reached the hotkey handler"
            } else if let working {
                result.verdict = .partial
                result.reason = "\(delays.count) of 30 tagged presses with \(working) reached the hotkey handler"
            } else {
                result.verdict = .no
                result.reason =
                    "the first tagged press of each way, flags or modifier keys, missed the hotkey handler, so no other key was sent"
            }
            return result
        }

        /// G8 by hand (T21): ⌃⌥⇧⌘K registered exclusively as a Carbon hotkey, then up to 30 s for the owner to press it
        /// once. Nothing is posted: a synthetic press does not fire a Carbon hotkey on macOS 27.2 (T13), so the press is
        /// the owner's.
        static func hotKeyByHand(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G8-press", verdict: .error, reason: "")
            let (installed, registered) = registerHotKey(UInt32(kVK_ANSI_K), in: run)
            result.measurements = [
                "combination": "⌃⌥⇧⌘K", "exclusive": true, "installEventHandler": Int(installed),
                "registerEventHotKey": Int(registered), "syntheticEventsPosted": 0,
            ]
            guard installed == noErr, registered == noErr else {
                result.reason =
                    "RegisterEventHotKey returned \(registered) and InstallEventHandler \(installed), so nothing was waited for"
                return result
            }
            NookBarLog.app.notice("Probes: waiting 30 s for the owner to press the hotkey")
            let registeredAt = Date()
            for _ in 0..<300 where HotKeyPresses.times.isEmpty {
                try? await Task.sleep(for: .milliseconds(100))
            }
            // A moment more, to count a press that runs the handler twice.
            try? await Task.sleep(for: .milliseconds(500))
            result.measurements["handlerRuns"] = HotKeyPresses.times.count
            result.measurements["firstPressAfterSeconds"] =
                HotKeyPresses.times.first.map { $0.timeIntervalSince(registeredAt) } ?? NSNull()
            if HotKeyPresses.times.isEmpty {
                result.verdict = .no
                result.reason = "no press of ⌃⌥⇧⌘K reached the hotkey handler within 30 s"
            } else {
                result.verdict = .yes
                result.reason = "a real press of ⌃⌥⇧⌘K ran the hotkey handler, with no permission asked for"
            }
            return result
        }

        /// Installs the hotkey handler, which notes the time of each press, and registers `code` with ⌃⌥⇧⌘
        /// exclusively; both go when the probe ends.
        private static func registerHotKey(_ code: UInt32, in run: ProbeRun) -> (
            installed: OSStatus, registered: OSStatus
        ) {
            HotKeyPresses.times = []
            var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            var handler: EventHandlerRef?
            let installed = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, _, _ in
                    // Carbon runs the handler on the main thread.
                    MainActor.assumeIsolated { HotKeyPresses.times.append(Date()) }
                    return noErr
                }, 1, &pressed, nil, &handler)
            var hotKey: EventHotKeyRef?
            let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
            let identifier = EventHotKeyID(signature: OSType(truncatingIfNeeded: SyntheticEvent.tag), id: 1)
            let registered = RegisterEventHotKey(
                code, modifiers, identifier, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKey)
            run.onCleanup {
                if let hotKey { _ = UnregisterEventHotKey(hotKey) }
                if let handler { _ = RemoveEventHandler(handler) }
            }
            return (installed, registered)
        }

        /// G9 (D10): (a) what a global and a local event monitor receive of tagged moves and scrolls on the probe's item
        /// P; (b) where a click-through window at the main menu level, tinted red at 50 %, sits in the window list
        /// against the Window Server's Menubar windows, and whether the menu bar's text and icons draw over the tint.
        static func monitorsAndOverlay(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G9", verdict: .error, reason: "")
            let pointer = ProbeEvents.pointer
            defer { ProbeEvents.returnPointer(to: pointer) }
            do {
                _ = run.statusItem(title: "P")
                await ProbeEvents.waitForOwnItems([ItemProbes.probeItem])
                guard ProbeEvents.ownFrames()[ItemProbes.probeItem] != nil else {
                    result.reason = "Accessibility did not list the probe's item"
                    return result
                }
                let monitors = try await monitorCounts()
                let overlay = await overlay(run)
                result.measurements = ["monitors": monitors, "overlay": overlay]
                let received = (monitors["globalTagged"] as? Int ?? 0) + (monitors["localTagged"] as? Int ?? 0)
                let order = overlay["overlayInFrontOfMenubar"] as? Bool
                if received > 0, let order {
                    result.verdict = .yes
                    result.reason =
                        "the monitors received \(received) of 15 tagged events, and the overlay sits \(order ? "in front of" : "behind") the Menubar window"
                } else if received > 0 || order != nil {
                    result.verdict = .partial
                    result.reason = "only one of the monitors and the overlay's place could be measured"
                } else {
                    result.verdict = .no
                    result.reason = "the monitors received no tagged event and the overlay's place is unknown"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// (a): 10 tagged moves across P and 5 tagged scrolls on it, from P's frame read just before them, counted by a
        /// global and a local monitor.
        private static func monitorCounts() async throws -> [String: Any] {
            let global = EventCounts()
            let local = EventCounts()
            let monitors = [
                NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { global.count($0) },
                NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { event in
                    local.count(event)
                    return event
                },
            ]
            defer { monitors.compactMap { $0 }.forEach(NSEvent.removeMonitor) }
            try await ProbeEvents.waitUntilStill()
            let sent = try await ProbeEvents.withSettledFrames([ItemProbes.probeItem]) { frames in
                guard let frame = frames[ItemProbes.probeItem] else {
                    throw ProbeEvents.Failure.refused("Accessibility did not list the probe's item")
                }
                // A sequence that the target check stops halfway starts again, counted afresh.
                global.reset()
                local.reset()
                for step in 0..<10 {
                    let x = frame.minX + 3 + (frame.width - 6) * CGFloat(step) / 9
                    try ProbeEvents.move(to: CGPoint(x: x, y: frame.midY))
                    try await Task.sleep(for: .milliseconds(30))
                }
                for _ in 0..<5 {
                    try ProbeEvents.scroll(at: CGPoint(x: frame.midX, y: frame.midY), lines: 1)
                    try await Task.sleep(for: .milliseconds(60))
                }
            }
            try await Task.sleep(for: .milliseconds(300))
            let access = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)
            return [
                "sentMoves": 10, "sentScrolls": 5, "attempts": sent.attempts,
                "globalMoves": global.moves, "globalScrolls": global.scrolls, "globalTagged": global.tagged,
                "localMoves": local.moves, "localScrolls": local.scrolls, "localTagged": local.tagged,
                "listenEventAccess": CGPreflightListenEventAccess(),
                "ioHIDListenAccess": access == kIOHIDAccessTypeGranted
                    ? "granted" : access == kIOHIDAccessTypeDenied ? "denied" : "unknown",
            ]
        }

        /// (b): one overlay window per menu bar for about a second, its place in the on-screen window list, and how
        /// it changes a picture of each menu bar.
        private static func overlay(_ run: ProbeRun) async -> [String: Any] {
            let bars = ProbeGuard.menuBars
            var before: [CGImage?] = []
            for bar in bars { before.append(try? await SCScreenshotManager.captureImage(in: bar)) }
            var windows: [NSWindow] = []
            for (screen, bar) in zip(NSScreen.screens, bars) {
                let rect = NSRect(x: bar.minX, y: screen.frame.maxY - bar.height, width: bar.width, height: bar.height)
                let window = OverlayWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
                window.level = .mainMenu
                window.ignoresMouseEvents = true
                window.isOpaque = false
                window.hasShadow = false
                window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5)
                window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                window.isReleasedWhenClosed = false
                window.setFrame(rect, display: true)
                window.orderFrontRegardless()
                windows.append(window)
            }
            run.onCleanup { windows.forEach { $0.orderOut(nil) } }
            try? await Task.sleep(for: .milliseconds(500))
            let order = windowOrder(overlays: windows.map(\.windowNumber))
            var displays: [[String: Any]] = []
            for (index, bar) in bars.enumerated() {
                guard let after = try? await SCScreenshotManager.captureImage(in: bar) else {
                    displays.append(["error": "no picture with the overlay"])
                    continue
                }
                try? ReadingProbes.png(after)?.write(to: run.folder.appending(path: "G9-overlay-display\(index).png"))
                var display: [String: Any] = ["file": "G9-overlay-display\(index).png"]
                if let earlier = before[index] {
                    try? ReadingProbes.png(earlier)?.write(
                        to: run.folder.appending(path: "G9-before-display\(index).png"))
                    display.merge(compare(earlier, after)) { $1 }
                }
                displays.append(display)
            }
            windows.forEach { $0.orderOut(nil) }
            let overlays = order.filter { $0["what"] as? String == "overlay" }
            let menubars = order.filter { $0["what"] as? String == "Menubar" }
            var inFront: Bool?
            if let overlay = overlays.first?["index"] as? Int, let menubar = menubars.first?["index"] as? Int {
                inFront = overlay < menubar
            }
            return [
                "level": Int(CGWindowLevelForKey(.mainMenuWindow)), "windowOrder": order, "displays": displays,
                "overlayInFrontOfMenubar": inFront ?? NSNull(),
            ]
        }

        /// The overlays and the Window Server's Menubar windows in the on-screen list, which runs front to back.
        private static func windowOrder(overlays: [Int]) -> [[String: Any]] {
            guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
            else { return [] }
            var entries: [[String: Any]] = []
            for (index, window) in list.enumerated() {
                let number = window[kCGWindowNumber as String] as? Int ?? 0
                let isOverlay = overlays.contains(number)
                let isMenubar =
                    window[kCGWindowOwnerName as String] as? String == "Window Server"
                    && window[kCGWindowName as String] as? String == "Menubar"
                guard isOverlay || isMenubar,
                    let bounds = window[kCGWindowBounds as String] as? [String: Double]
                else { continue }
                entries.append([
                    "index": index, "what": isOverlay ? "overlay" : "Menubar",
                    "layer": window[kCGWindowLayer as String] as? Int ?? 0,
                    "bounds": [bounds["X"] ?? 0, bounds["Y"] ?? 0, bounds["Width"] ?? 0, bounds["Height"] ?? 0],
                ])
            }
            return entries
        }

        /// How the overlay changed a menu bar's picture: the share of glyph pixels (text and icons, far from the
        /// strip's median brightness) that kept their colour, and the share of the other pixels that changed. Glyphs
        /// that keep their colour while the rest turns red mean the menu bar draws over the overlay.
        private static func compare(_ before: CGImage, _ after: CGImage) -> [String: Any] {
            guard let old = Pixels(before), let new = Pixels(after), old.width == new.width, old.height == new.height
            else { return ["compared": false] }
            var histogram = [Int](repeating: 0, count: 64)
            for y in stride(from: 0, to: old.height, by: 2) {
                for x in stride(from: 0, to: old.width, by: 2) {
                    histogram[min(63, Int(old.luminance(x, y) * 64))] += 1
                }
            }
            let total = histogram.reduce(0, +)
            var running = 0
            let median =
                Double(
                    histogram.firstIndex { count in
                        running += count
                        return running * 2 >= total
                    } ?? 32) / 64
            var glyphs = 0
            var glyphsKept = 0
            var others = 0
            var othersChanged = 0
            for y in stride(from: 0, to: old.height, by: 2) {
                for x in stride(from: 0, to: old.width, by: 2) {
                    let changed = old.difference(from: new, x, y) > 25
                    if abs(old.luminance(x, y) - median) > 0.3 {
                        glyphs += 1
                        if !changed { glyphsKept += 1 }
                    } else {
                        others += 1
                        if changed { othersChanged += 1 }
                    }
                }
            }
            return [
                "compared": true, "medianLuminance": median, "glyphPixels": glyphs,
                "glyphsKeptShare": glyphs > 0 ? Double(glyphsKept) / Double(glyphs) : NSNull(),
                "othersChangedShare": others > 0 ? Double(othersChanged) / Double(others) : NSNull(),
            ]
        }
    }

    /// The times the hotkey handler ran (G8).
    private enum HotKeyPresses {
        static var times: [Date] = []
    }

    /// What one event monitor received (G9).
    private final class EventCounts {
        private(set) var moves = 0
        private(set) var scrolls = 0
        private(set) var tagged = 0

        func reset() {
            moves = 0
            scrolls = 0
            tagged = 0
        }

        func count(_ event: NSEvent) {
            if event.type == .mouseMoved { moves += 1 }
            if event.type == .scrollWheel { scrolls += 1 }
            if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.tag { tagged += 1 }
        }
    }

    /// A window that may sit on the menu bar: AppKit would otherwise move it below.
    private final class OverlayWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// A picture's pixels as 8-bit sRGB, for comparing two pictures quickly.
    private struct Pixels {
        let width: Int
        let height: Int
        private let bytes: [UInt8]

        init?(_ image: CGImage) {
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard
                    let context = CGContext(
                        data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                        bytesPerRow: image.width * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            guard drawn else { return nil }
            self.bytes = bytes
        }

        func luminance(_ x: Int, _ y: Int) -> Double {
            let index = (y * width + x) * 4
            return (0.299 * Double(bytes[index]) + 0.587 * Double(bytes[index + 1]) + 0.114 * Double(bytes[index + 2]))
                / 255
        }

        /// The largest difference of one colour channel at a pixel, from 0 to 255.
        func difference(from other: Pixels, _ x: Int, _ y: Int) -> Int {
            let index = (y * width + x) * 4
            return (0..<3).map { abs(Int(bytes[index + $0]) - Int(other.bytes[index + $0])) }.max() ?? 0
        }
    }
#endif
