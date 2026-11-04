#if DEBUG
    import AppKit
    import ApplicationServices
    import CoreGraphics

    /// The gates that act on the helper's items: G2 (⌘-drag), G4 (the signals of an open menu) and G5 (kill -9). The
    /// helper's item H stands in for another app's item, but the helper has NookBar's bundle (Q2), and every event
    /// targets H or the probe's own item P (R3).
    enum ItemProbes {
        static let probeItem = "nookbar.probe.P"

        /// G2 (D3): a tagged ⌘-drag of H across P, then back, with the pointer returned to where it was. When the quick
        /// drag of D3 does not move H, a drag at a hand's pace is tried once.
        static func drag(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G2", verdict: .error, reason: "")
            let pointer = ProbeEvents.pointer
            defer { ProbeEvents.returnPointer(to: pointer) }
            do {
                let helper = try await run.helper()
                _ = run.statusItem(title: "P")
                _ = try await helper.send("item H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem, probeItem])
                guard let start = pair() else {
                    result.reason = "Accessibility did not list the helper's item and the probe's item"
                    return result
                }
                let tap = ProbeEventTap()
                run.onCleanup { tap?.stop() }
                result.measurements = [
                    "accessibilityTrusted": AXIsProcessTrusted(), "postEventAccess": CGPreflightPostEventAccess(),
                    "tapAvailable": tap != nil, "helperStart": ProbeValues.rectangle(start.helper),
                    "probeStart": ProbeValues.rectangle(start.probe),
                ]
                var drags: [[String: Any]] = []
                var working: (name: String, pace: ProbeEvents.Pace)?
                for (name, pace) in [("quick", ProbeEvents.Pace.quick), ("held", ProbeEvents.Pace.held)] {
                    var across = try await dragAcross(pace: pace, tap: tap)
                    across["pace"] = name
                    drags.append(across)
                    if across["swapped"] as? Bool == true {
                        working = (name, pace)
                        break
                    }
                    // A drag that the menu bar took for a click leaves the helper's menu open.
                    _ = try await helper.send("closemenu H")
                }
                var restored = false
                if let working {
                    var back = try await dragAcross(pace: working.pace, tap: tap)
                    back["pace"] = working.name
                    back["back"] = true
                    drags.append(back)
                    restored = back["swapped"] as? Bool == true
                }
                result.measurements["drags"] = drags
                if let working, restored {
                    result.verdict = .yes
                    result.reason =
                        "a tagged ⌘-drag at the \(working.name) pace moved the helper's item across P and back"
                } else if let working {
                    result.verdict = .partial
                    result.reason =
                        "a tagged ⌘-drag at the \(working.name) pace moved the helper's item across P, but the drag back did not"
                } else {
                    result.verdict = .no
                    result.reason = "neither a quick nor a held tagged ⌘-drag moved the helper's item across P"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// One ⌘-drag of H to the far side of P, from frames read just before it, then up to 3 s for Accessibility to
        /// show H there. The drop point lies inside P, past its middle, so that H lands next to P and no other item
        /// moves.
        private static func dragAcross(pace: ProbeEvents.Pace, tap: ProbeEventTap?) async throws -> [String: Any] {
            try await ProbeEvents.waitUntilStill()
            var record: [String: Any] = ["swapped": false]
            var leftOfProbe = false
            let drag = try await ProbeEvents.withSettledFrames([ReadingProbes.helperItem, probeItem]) { frames in
                guard let helper = frames[ReadingProbes.helperItem], let probe = frames[probeItem] else {
                    throw ProbeEvents.Failure.refused(
                        "Accessibility did not list the helper's item and the probe's item")
                }
                leftOfProbe = helper.minX < probe.minX
                let from = CGPoint(x: helper.midX, y: helper.midY)
                let to = CGPoint(x: leftOfProbe ? probe.maxX - 3 : probe.minX + 3, y: probe.midY)
                record["from"] = ProbeValues.point(from)
                record["to"] = ProbeValues.point(to)
                tap?.reset()
                let began = Date()
                try await ProbeEvents.drag(from: from, to: to, pace: pace)
                let released = Date()
                record["postedMilliseconds"] = ProbeValues.milliseconds(from: began, to: released)
                return released
            }
            let released = drag.value
            record["attempts"] = drag.attempts
            for _ in 0..<60 {
                try await Task.sleep(for: .milliseconds(50))
                guard let now = pair(), (now.helper.minX < now.probe.minX) != leftOfProbe else { continue }
                record["swapped"] = true
                record["swappedAfterMilliseconds"] = ProbeValues.milliseconds(from: released, to: Date())
                break
            }
            if let now = pair() {
                record["helperAfter"] = ProbeValues.rectangle(now.helper)
                record["probeAfter"] = ProbeValues.rectangle(now.probe)
            }
            if let tap {
                record["tapTagged"] = tap.tagged
                record["tapUntagged"] = tap.untagged
            }
            return record
        }

        private static func pair() -> (helper: CGRect, probe: CGRect)? {
            let frames = ProbeEvents.ownFrames()
            guard let helper = frames[ReadingProbes.helperItem], let probe = frames[probeItem] else { return nil }
            return (helper, probe)
        }

        /// G4 (D5): the signals that H's menu is open, once after AXPress on H's element and once after a tagged click
        /// at H's centre: a new window of the helper in the window list, with its level, and kAXMenuOpenedNotification
        /// through an observer on the helper's pid, each as a delay from the action. Each menu is closed with
        /// kAXCancelAction, or by the helper when that does not close it.
        static func menuSignals(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G4", verdict: .error, reason: "")
            let pointer = ProbeEvents.pointer
            defer { ProbeEvents.returnPointer(to: pointer) }
            do {
                let helper = try await run.helper()
                _ = try await helper.send("item H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                guard let element = ProbeMenuBar.element(identifier: ReadingProbes.helperItem, pid: helper.pid),
                    ProbeMenuBar.frame(of: element) != nil
                else {
                    result.reason = "Accessibility did not list the helper's item"
                    return result
                }
                guard let observer = MenuObserver(pid: helper.pid) else {
                    result.reason = "no accessibility observer could be made for the helper"
                    return result
                }
                run.onCleanup { observer.stop() }
                result.measurements["observerRegistration"] = observer.registration
                result.measurements["popUpMenuLevel"] = Int(CGWindowLevelForKey(.popUpMenuWindow))

                // AXPress may return only once the menu closes, so it runs off the main actor while this one watches.
                AXUIElementSetMessagingTimeout(element, 1)
                let target = PressTarget(element: element)
                var baseline = windows(of: helper.pid)
                observer.reset()
                var began = Date()
                let press = Task.detached { target.press() }
                var byPress = await signals(since: began, pid: helper.pid, baseline: baseline, observer: observer)
                byPress["closedBy"] = try await close(element, helper: helper, observer: observer, baseline: baseline)
                let pressed = await press.value
                byPress["axPressResult"] = Int(pressed.result)
                byPress["axPressMilliseconds"] = pressed.milliseconds

                try await ProbeEvents.waitUntilStill()
                baseline = windows(of: helper.pid)
                observer.reset()
                let click = try await ProbeEvents.withSettledFrames([ReadingProbes.helperItem]) { frames in
                    guard let item = frames[ReadingProbes.helperItem] else {
                        throw ProbeEvents.Failure.refused("Accessibility did not list the helper's item")
                    }
                    let clicked = Date()
                    try await ProbeEvents.click(at: CGPoint(x: item.midX, y: item.midY))
                    return clicked
                }
                began = click.value
                var byClick = await signals(since: began, pid: helper.pid, baseline: baseline, observer: observer)
                byClick["attempts"] = click.attempts
                byClick["closedBy"] = try await close(element, helper: helper, observer: observer, baseline: baseline)

                result.measurements["AXPress"] = byPress
                result.measurements["click"] = byClick
                let seen = [byPress, byClick].map {
                    (window: $0["windowSeen"] as? Bool == true, notification: $0["notificationSeen"] as? Bool == true)
                }
                if seen.allSatisfy({ $0.window && $0.notification }) {
                    result.verdict = .yes
                    result.reason =
                        "AXPress and a tagged click both open the helper's menu, and both its window and kAXMenuOpenedNotification show it"
                } else if seen.contains(where: { $0.window || $0.notification }) {
                    result.verdict = .partial
                    result.reason = "only some of the opening ways or signals showed the helper's menu"
                } else {
                    result.verdict = .no
                    result.reason = "neither AXPress nor a tagged click showed a sign of the helper's menu"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// Up to 2 s of the two signals that a menu of `pid` opened, with their delays from `began`.
        private static func signals(
            since began: Date, pid: pid_t, baseline: [Int: Int], observer: MenuObserver
        ) async -> [String: Any] {
            var window: (delay: Double, level: Int)?
            for _ in 0..<100 {
                if window == nil, let level = windows(of: pid).first(where: { baseline[$0.key] == nil })?.value {
                    window = (ProbeValues.milliseconds(from: began, to: Date()), level)
                }
                if window != nil && observer.opened != nil { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return [
                "windowSeen": window != nil,
                "windowDelayMilliseconds": window.map { $0.delay } ?? NSNull(),
                "windowLevel": window.map { $0.level } ?? NSNull(),
                "notificationSeen": observer.opened != nil,
                "notificationDelayMilliseconds": observer.opened.map { ProbeValues.milliseconds(from: began, to: $0) }
                    ?? NSNull(),
            ]
        }

        /// Closes H's menu with kAXCancelAction on the menu, or asks the helper to close it when that does not close
        /// it; returns which of the two did.
        private static func close(
            _ item: AXUIElement, helper: ProbeHelperClient, observer: MenuObserver, baseline: [Int: Int]
        ) async throws -> String {
            let windowOpened = windows(of: helper.pid).keys.contains { baseline[$0] == nil }
            guard windowOpened || observer.opened != nil else {
                _ = try await helper.send("closemenu H")
                return "no signal of a menu; the helper was asked to close one in case"
            }
            func closed() async -> Bool {
                for _ in 0..<50 {
                    if observer.closed != nil { return true }
                    if windowOpened && windows(of: helper.pid).keys.allSatisfy({ baseline[$0] != nil }) { return true }
                    try? await Task.sleep(for: .milliseconds(20))
                }
                return false
            }
            let menu =
                observer.menu
                ?? ProbeMenuBar.elements(item, kAXChildrenAttribute).first {
                    ProbeMenuBar.string($0, kAXRoleAttribute) == kAXMenuRole
                }
            if let menu {
                AXUIElementSetMessagingTimeout(menu, 0.5)
                _ = AXUIElementPerformAction(menu, kAXCancelAction as CFString)
                if await closed() { return "kAXCancelAction" }
            }
            _ = try await helper.send("closemenu H")
            return await closed() ? "helper" : "still open"
        }

        /// The on-screen windows of `pid`: window number to layer.
        private static func windows(of pid: pid_t) -> [Int: Int] {
            guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
            else { return [:] }
            var windows: [Int: Int] = [:]
            for window in list where window[kCGWindowOwnerPID as String] as? Int == Int(pid) {
                if let number = window[kCGWindowNumber as String] as? Int,
                    let layer = window[kCGWindowLayer as String] as? Int
                {
                    windows[number] = layer
                }
            }
            return windows
        }

        /// G5 (D6): whether P comes back once the helper, whose two dividers push P off the menu bar, dies by kill -9,
        /// and after how long. The dividers take G1's longest working length: G1 found that one divider pushes no
        /// further than that, and that a longer one is dropped.
        static func helperKill(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G5", verdict: .error, reason: "")
            do {
                let helper = try await run.helper()
                _ = try await helper.send("divider X 1")
                _ = try await helper.send("divider Y 1")
                await ProbeEvents.waitForOwnItems(["nookbar.probe.helper.X", "nookbar.probe.helper.Y"])
                let item = run.statusItem(title: "P")
                item.button?.title = ""
                item.button?.image = ReadingProbes.redSquare()
                await ProbeEvents.waitForOwnItems([probeItem, "nookbar.probe.helper.X", "nookbar.probe.helper.Y"])
                let frames = ProbeEvents.ownFrames()
                guard let start = frames[probeItem], let near = frames["nookbar.probe.helper.X"],
                    let far = frames["nookbar.probe.helper.Y"], start.minX < min(near.minX, far.minX)
                else {
                    result.reason = "Accessibility did not show the probe's item left of the helper's two dividers"
                    result.measurements["framesFound"] = frames.keys.sorted()
                    return result
                }
                let length = dividerLength(in: run.folder)
                _ = try await helper.send("length X \(length.points)")
                _ = try await helper.send("length Y \(length.points)")
                try await Task.sleep(for: .milliseconds(800))
                let pushed = ProbeEvents.ownFrames()[probeItem]
                let pushedOff = !ProbeMenuBar.isOnMenuBar(pushed)
                let shownWhilePushed = await ReadingProbes.squareOnDisplays(
                    blue: false, savingAs: "G5-pushed", in: run.folder)

                let killed = Date()
                _ = kill(helper.pid, SIGKILL)
                var returned: (after: Double, frame: CGRect)?
                for _ in 0..<50 {
                    try await Task.sleep(for: .milliseconds(100))
                    if let frame = ProbeEvents.ownFrames()[probeItem], ProbeMenuBar.isOnMenuBar(frame) {
                        returned = (ProbeValues.milliseconds(from: killed, to: Date()), frame)
                        break
                    }
                }
                try await Task.sleep(for: .milliseconds(500))
                let helperItemsLeft = ProbeEvents.ownFrames().keys.filter { $0.hasPrefix("nookbar.probe.helper.") }
                let shownAfter = await ReadingProbes.squareOnDisplays(blue: false, savingAs: "G5-after", in: run.folder)
                result.measurements = [
                    "dividerLength": length.points, "dividerLengthFrom": length.source,
                    "probeStart": ProbeValues.rectangle(start),
                    "probeWhilePushed": pushed.map(ProbeValues.rectangle)
                        ?? NSNull(),
                    "pushedOffMainDisplay": pushedOff, "probeShownWhilePushed": shownWhilePushed,
                    "returnedAfterMilliseconds": returned.map { $0.after } ?? NSNull(),
                    "probeAfter": returned.map { ProbeValues.rectangle($0.frame) } ?? NSNull(),
                    "probeShownAfter": shownAfter, "helperItemsListedAfter": helperItemsLeft.sorted(),
                ]
                if !pushedOff {
                    result.verdict = .partial
                    result.reason =
                        "two \(length.points) pt dividers did not push the probe's item off the main display"
                } else if let returned, helperItemsLeft.isEmpty {
                    result.verdict = .yes
                    result.reason =
                        "after kill -9 of the helper, its dividers went and the probe's item was back on the menu bar within \(Int(returned.after)) ms"
                } else {
                    result.verdict = .no
                    result.reason = "the probe's item was not back on the menu bar 5 s after kill -9 of the helper"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// G1's longest working divider length from this run's folder, or the 1200 pt that G1 measured on this Mac on
        /// 2026-11-04.
        private static func dividerLength(in folder: URL) -> (points: Int, source: String) {
            guard let data = try? Data(contentsOf: folder.appending(path: "G1.json")),
                let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let measurements = document["measurements"] as? [String: Any],
                let length = measurements["longestWorkingLength"] as? Double, length > 0
            else { return (1200, "G1 on 2026-11-04") }
            return (Int(length), "G1.json")
        }
    }

    /// The menu notifications of one process, through an AXObserver on its pid (G4).
    private final class MenuObserver {
        private(set) var opened: Date?
        private(set) var closed: Date?
        private(set) var menu: AXUIElement?
        /// The AXError of each notification's registration.
        private(set) var registration: [String: Int] = [:]
        private var observer: AXObserver?

        init?(pid: pid_t) {
            var created: AXObserver?
            let status = AXObserverCreate(
                pid,
                { _, element, notification, info in
                    guard let info else { return }
                    let name = notification as String
                    // The observer's source runs on the main run loop.
                    MainActor.assumeIsolated {
                        Unmanaged<MenuObserver>.fromOpaque(info).takeUnretainedValue().arrived(name, element)
                    }
                }, &created)
            guard status == .success, let created else { return nil }
            observer = created
            let application = AXUIElementCreateApplication(pid)
            let info = Unmanaged.passUnretained(self).toOpaque()
            for name in [kAXMenuOpenedNotification, kAXMenuClosedNotification] {
                registration[name] = Int(
                    AXObserverAddNotification(created, application, name as CFString, info).rawValue)
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        }

        func reset() {
            opened = nil
            closed = nil
            menu = nil
        }

        func stop() {
            guard let observer else { return }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }

        private func arrived(_ name: String, _ element: AXUIElement) {
            if name == kAXMenuOpenedNotification, opened == nil {
                opened = Date()
                menu = element
            } else if name == kAXMenuClosedNotification, closed == nil {
                closed = Date()
            }
        }
    }

    /// An item's accessibility element for a detached task: AXUIElement calls may come from any thread.
    private nonisolated struct PressTarget: @unchecked Sendable {
        let element: AXUIElement

        /// AXPress, with its AXError and how long the call took.
        func press() -> (result: Int32, milliseconds: Double) {
            let began = Date()
            let error = AXUIElementPerformAction(element, kAXPressAction as CFString)
            return (error.rawValue, ProbeValues.milliseconds(from: began, to: Date()))
        }
    }
#endif
