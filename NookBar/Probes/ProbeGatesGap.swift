#if DEBUG
    import AppKit
    import NookBarCore
    import ScreenCaptureKit

    /// G12 (SPEC-FURL-2026-11-21-002): whether NookBar could turn the Hidden zone's extension off while that zone shows,
    /// and on again before it collapses, and find it back beside its divider every time, as ADR-FURL-2026-11-25-001 asks
    /// before the gap beside a shown zone's divider goes (findings 18 and 19). The probe makes NookBar's five items again,
    /// as G10 does, with three blue items of the helper on their left, then runs 50 cycles of showing and collapsing, and
    /// 10 more in which the helper adds and removes an item on the left while the extension is off. It posts no event and
    /// activates no app: only the probe's own items change length, and its extension goes off and on.
    enum GapProbes {
        static let cycles = 50
        static let churnCycles = 10
        /// How long the extension may take to come back beside its divider once it is on (R1).
        static let placeDeadline: TimeInterval = 2
        /// G12's own deadline, inside the 180 s `scripts/probes.sh` gives a run.
        static let deadline: TimeInterval = 150
        static let helperNames = ["H1", "H2", "H3"]

        static func helperIdentifier(_ name: String) -> String { "nookbar.probe.helper." + name }

        static func hideWhileShown(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G12", verdict: .error, reason: "")
            let started = Date()
            let nookBarKeysBefore = NookBarDefaults.keys()
            let controlCenterBefore = controlCenterProbeKeys()
            guard let bar = ProbeGuard.menuBars.first, let main = NSScreen.screens.first else {
                result.reason = "no main display"
                return result
            }
            let length = CGFloat(CollapsedLength().length(forWidth: Double(main.frame.width)))
            result.measurements["mainDisplayWidth"] = Double(main.frame.width)
            result.measurements["collapsedLength"] = Double(length)
            do {
                guard let items = await RoomProbes.makeItems(run, into: &result), let extensionItem = items["HE"] else {
                    if result.reason.isEmpty { result.reason = "the probe's items were not made" }
                    return result
                }
                RoomProbes.apply(.shown, to: items)
                let helper = try await run.helper()
                for name in helperNames { _ = try await helper.send("blueitem \(name)") }
                await ProbeEvents.waitForOwnItems(helperNames.map(helperIdentifier))
                let setup = ProbeEvents.ownFrames()
                let helperFrames = helperNames.compactMap { setup[helperIdentifier($0)] }
                let probeMinX = RoomProbes.pairOrder.compactMap { setup[RoomProbes.identifier($0.title)]?.minX }.min()
                guard helperFrames.count == helperNames.count, let icon = setup[RoomProbes.identifier("I")],
                    let probeMinX, helperFrames.allSatisfy({ $0.maxX <= probeMinX + 1 })
                else {
                    result.reason = "Accessibility did not show the helper's three items left of the probe's five items"
                    result.measurements["framesFound"] = setup.keys.sorted()
                    return result
                }
                // The main display's menu bar must hold the items: its length and picture are what G12 measures.
                guard ([icon] + helperFrames).allSatisfy({ $0.minX >= bar.minX && $0.maxX <= bar.maxX }) else {
                    result.reason =
                        "the probe's items are on another display's menu bar; click a window on the main display, then run "
                        + "G12 again"
                    result.measurements["iconFrame"] = ProbeValues.rectangle(icon)
                    return result
                }
                // Where the helper's items show while every zone shows: the strip a collapse must clear of blue (R1).
                let stripMinX = helperFrames.map(\.minX).min() ?? icon.minX
                let strip = CGRect(x: stripMinX, y: bar.minY, width: max(1, icon.minX - stripMinX), height: bar.height)
                result.measurements["strip"] = ProbeValues.rectangle(strip)

                var records: [[String: Any]] = []
                var placed: [Double] = []
                var churnPlaced: [Double] = []
                var sides: [String: Int] = [:]
                var failure: String?
                loop: for index in 0..<(cycles + churnCycles) {
                    let number = index + 1
                    guard Date().timeIntervalSince(started) < deadline else {
                        failure = "G12 ran out of time after \(index) cycles"
                        break
                    }
                    let churn = index >= cycles
                    var record: [String: Any] = ["cycle": number, "churn": churn]
                    // Shown: every divider 1 pt, every extension 0 pt, then the Hidden extension off.
                    RoomProbes.apply(.shown, to: items)
                    try? await Task.sleep(for: .milliseconds(200))
                    extensionItem.isVisible = false
                    try? await Task.sleep(for: .milliseconds(300))
                    if churn {
                        // Another app's item comes and goes while the extension is off (R1.c).
                        _ = try await helper.send("blueitem C\(number)")
                        try? await Task.sleep(for: .milliseconds(700))
                        _ = try await helper.send("remove C\(number)")
                        try? await Task.sleep(for: .milliseconds(400))
                    }
                    let shown = windowFrames(items)
                    record["dividerToIconGap"] = gap(shown["HD"], shown["I"]).map(Double.init) ?? NSNull()
                    guard adjacent(shown["HD"], shown["I"]) else {
                        failure = "cycle \(number): with HE off, HD's window does not end where I's begins"
                        record["frames"] = describe(shown)
                        records.append(record)
                        break loop
                    }
                    // Collapsed: the extension on, waited for beside its divider, then both pairs long.
                    let turnedOn = Date()
                    extensionItem.isVisible = true
                    var side: String?
                    while Date().timeIntervalSince(turnedOn) < placeDeadline {
                        side = sideOfDivider(windowFrames(items))
                        if side != nil { break }
                        try? await Task.sleep(for: .milliseconds(10))
                    }
                    guard let side else {
                        failure = "cycle \(number): HE was not beside HD \(Int(placeDeadline)) s after it was turned on"
                        record["frames"] = describe(windowFrames(items))
                        records.append(record)
                        break loop
                    }
                    let milliseconds = ProbeValues.milliseconds(from: turnedOn, to: Date())
                    record["placedAfterMilliseconds"] = milliseconds
                    record["side"] = side
                    sides[side, default: 0] += 1
                    if churn { churnPlaced.append(milliseconds) } else { placed.append(milliseconds) }
                    RoomProbes.apply(.collapsed(length), to: items)
                    try? await Task.sleep(for: .milliseconds(450))
                    let blue = await blueIn(
                        strip, savingAs: number % 10 == 0 ? "G12-cycle\(number).png" : nil, in: run.folder)
                    record["blueLeftWhenCollapsed"] = blue ?? NSNull()
                    guard blue == false else {
                        _ = await blueIn(strip, savingAs: "G12-cycle\(number)-failed.png", in: run.folder)
                        failure =
                            blue == nil
                            ? "cycle \(number): no picture of the main menu bar"
                            : "cycle \(number): a blue item of the helper still shows with both pairs collapsed"
                        record["frames"] = describe(windowFrames(items))
                        records.append(record)
                        break loop
                    }
                    records.append(record)
                }
                RoomProbes.apply(.shown, to: items)
                extensionItem.isVisible = true
                try? await Task.sleep(for: .milliseconds(600))
                result.measurements["cycles"] = records
                result.measurements["cyclesDone"] = records.count
                result.measurements["placedAfterMilliseconds"] = summary(placed)
                result.measurements["churnPlacedAfterMilliseconds"] = summary(churnPlaced)
                result.measurements["sides"] = sides
                result.measurements["seconds"] = Date().timeIntervalSince(started)
                // R2: what AppKit wrote while the extension went off and on; the run removes NookBar's keys at its end.
                result.measurements["nookBarKeysAdded"] = NookBarDefaults.keys().subtracting(nookBarKeysBefore).sorted()
                let controlCenterAfter = controlCenterProbeKeys()
                result.measurements["controlCenterProbeKeysAdded"] = controlCenterAfter.subtracting(controlCenterBefore)
                    .sorted()
                result.measurements["controlCenterProbeKeysRemoved"] = controlCenterBefore.subtracting(
                    controlCenterAfter
                ).sorted()
                if let failure {
                    result.verdict = .no
                    result.reason = failure
                } else {
                    result.verdict = .yes
                    result.reason =
                        "in \(cycles + churnCycles) cycles HE came back beside HD each time it was turned on, HD met I "
                        + "while HE was off, and the collapse hid the helper's items"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// The windows of the probe's own items that show, by title (`I`, `HE`, `HD`, `AE`, `AD`): an item turned off has
        /// none, and a window still at x 0 is not placed yet (finding 18).
        private static func windowFrames(_ items: [String: NSStatusItem]) -> [String: CGRect] {
            var frames: [String: CGRect] = [:]
            for (title, item) in items where item.isVisible {
                if let frame = item.button?.window?.frame, frame.minX != 0 { frames[title] = frame }
            }
            return frames
        }

        /// Whether `left`'s window ends where `right`'s begins, within 1 pt.
        private static func adjacent(_ left: CGRect?, _ right: CGRect?) -> Bool {
            guard let left, let right else { return false }
            return abs(left.maxX - right.minX) <= 1
        }

        private static func gap(_ left: CGRect?, _ right: CGRect?) -> CGFloat? {
            guard let left, let right else { return nil }
            return right.minX - left.maxX
        }

        /// Where HE is once it touches HD: `right` between HD and I, as NookBar makes the pair, or `left` just left of HD
        /// with HD still beside I (a pair either way round, HIDE-31); nil while it touches neither way.
        private static func sideOfDivider(_ frames: [String: CGRect]) -> String? {
            guard let extensionFrame = frames["HE"], let divider = frames["HD"], let icon = frames["I"] else {
                return nil
            }
            if adjacent(divider, extensionFrame) && adjacent(extensionFrame, icon) { return "right" }
            if adjacent(extensionFrame, divider) && adjacent(divider, icon) { return "left" }
            return nil
        }

        private static func describe(_ frames: [String: CGRect]) -> [String: [Double]] {
            frames.mapValues(ProbeValues.rectangle)
        }

        /// The count, median, 95th percentile and largest of `values`.
        private static func summary(_ values: [Double]) -> [String: Any] {
            let sorted = values.sorted()
            func at(_ fraction: Double) -> Any {
                guard !sorted.isEmpty else { return NSNull() }
                return sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * fraction).rounded()))]
            }
            return ["count": sorted.count, "p50": at(0.5), "p95": at(0.95), "max": sorted.last ?? NSNull()]
        }

        /// Whether a blue square shows in `strip` of the main menu bar, nil without a picture; `name` keeps the picture.
        private static func blueIn(_ strip: CGRect, savingAs name: String?, in folder: URL) async -> Bool? {
            guard let image = try? await SCScreenshotManager.captureImage(in: strip) else { return nil }
            if let name, let data = ReadingProbes.png(image) { try? data.write(to: folder.appending(path: name)) }
            return ReadingProbes.showsSquare(image, blue: true)
        }

        /// Control Center's preference keys that name one of the probe's items, read only (R2).
        private static func controlCenterProbeKeys() -> Set<String> {
            let domain = "com.apple.controlcenter" as CFString
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            let keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            return Set(((keys as? [String]) ?? []).filter { $0.contains("nookbar.probe") })
        }
    }
#endif
