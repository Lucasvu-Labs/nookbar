#if DEBUG
    import AppKit
    import NookBarCore
    import ScreenCaptureKit

    /// G13 (SPEC-FURL-2026-11-24-003, SPEC-FURL-2026-11-24-004): whether a third item of NookBar's own, right of the
    /// Hidden divider, keeps MenuBarAgent's « off the widest display's menu bar while both bars still hide the items
    /// left of the pair. MenuBarAgent draws the « when the first item that does not fit, the pair's divider, would fit
    /// beside the front app's name (finding 43), and the spanning pair cannot grow: its divider is at the widest
    /// display's ceiling and its extension at the length the narrowest bar keeps (ADR-FURL-2026-11-24-002). Length
    /// right of the divider moves the place the divider would start at to the left, so G13 adds that length as an item
    /// of its own, F.
    ///
    /// F sits between the divider and the extension, as NookBar's own filler does (SPEC-FURL-2026-11-24-004): the probe
    /// makes its six items in NookBar's creation order and works the samples out with NookBar's own rule,
    /// `HiddenFiller`. The extension so stays against the icon and is still the first item a notched bar has no room
    /// for. Runs 1 to 3 of 2026-11-24 had F between the extension and the icon (finding 44).
    ///
    /// With two displays of different widths and the widest in use, it makes G11's items with F among them, then
    /// measures the same samples twice, with each display in use, as G11 does: the owner's one click makes the other
    /// display the one in use, and one more brings the first back with a sample collapsed. `G13-lg` measures the first
    /// phase alone, with fewer samples and no click. It posts no event and activates no app (R4): only the lengths of
    /// its own items change.
    enum FillerProbes {
        /// G13's own deadline, counted from the session's start (D3). The run takes about 10 s before that for its items
        /// and the helper, and up to 36 s after it for the restore check, so it ends inside the 180 s `scripts/probes.sh`
        /// gives a run that does not name G11 (review F2).
        static let deadline = Duration.seconds(122)
        /// How long the owner has for the click that makes the other display the one in use (R1.c). The prompt for the
        /// way back waits no longer than what is left of the deadline.
        static let promptWait = Duration.seconds(60)
        /// The first prompt is shown only while the deadline leaves its whole wait and this much for the first reads
        /// after it; otherwise the run stops there, rather than ask for a click it could not wait out (review F6).
        static let afterPrompt = Duration.seconds(5)
        /// How often a phase reads every zone shown again because the bar in use was laid out anew.
        static let maximumRecalibrations = 3
        /// The prompt for the way back waits at least this long; that switch is left out when less of the deadline is
        /// left.
        static let shortestWait = Duration.seconds(15)
        /// The probe's items in NookBar's creation order, right to left: G11's five with F between HE and HD.
        static let titles = RoomProbes.order.map(\.title)
        /// The samples `G13-lg` takes: nine in about 12 s, so that the phase ends before the screen capture indicator
        /// comes, about 20 s into a run, and macOS lays the bar out anew (finding 44).
        static let shortList: Set<String> = ["B0", "K+", "K0", "K-", "T600", "T340", "T200", "T120", "T40"]
        /// F's lengths with NookBar's own pair: the samples the verdict counts (R3).
        static let fillerLengths: [Double] = [20, 40, 80, 120, 160, 200, 260, 340, 450, 600]
        /// How far right of the front app's name the control K+ puts the place the divider would start at, and how far
        /// left of it K- does (R2).
        static let controlOffset = 60.0
        /// The shortest Hidden extension a control takes.
        static let shortestControl = 400.0
        /// The sample collapsed while the first display is made the one in use again (R1).
        static let switchSample = "T120"

        /// One sample: its lengths, the zones NookBar would show with them, and whether the verdict counts it (R3).
        struct Candidate {
            let name: String
            let lengths: RoomProbes.Lengths
            let visibility: ZoneVisibility
            var graded = false
        }

        /// What one sample showed, for the verdict.
        struct Outcome {
            let name: String
            let graded: Bool
            let inUse: Int
            /// The displays whose bar showed the helper's blue square with every zone shown, so that a picture can tell
            /// whether a sample hides it there. A narrower bar that is full has no room for it even then.
            let judged: [Int]
            /// Every judged bar lost the helper's blue square.
            let hides: Bool
            /// Both bars kept the icon's red square in place.
            let redStays: Bool
            /// The displays whose bar showed a MenuBarAgent button that it did not show with every zone shown.
            let newButtons: [Int]
            /// NookBar's check read the bar in use in order with nothing dropped, and F, when drawn, met the icon.
            let clean: Bool
        }

        /// One sample's reads: its record for the result file, each bar's picture, MenuBarAgent's buttons, and where the
        /// icon's window started with every zone shown, just before the sample's lengths were set.
        private struct Reading {
            var record: [String: Any]
            var bars: [Int: PairProbes.BarReading]
            var buttons: [[String: Any]]
            var outcome: Outcome
            var shownIconX: Double?
        }

        /// G13: both phases and the way back.
        static func filler(_ run: ProbeRun) async -> ProbeResult {
            await gate(run, name: "G13", onlyWidest: false)
        }

        /// `G13-lg`: the widest display's phase alone, with `shortList`'s samples and no click.
        static func widestOnly(_ run: ProbeRun) async -> ProbeResult {
            await gate(run, name: "G13-lg", onlyWidest: true)
        }

        private static func gate(_ run: ProbeRun, name: String, onlyWidest: Bool) async -> ProbeResult {
            var result = ProbeResult(name: name, verdict: .error, reason: "")
            let marker = run.folder.appending(path: PairProbes.switchMarker)
            try? FileManager.default.removeItem(at: marker)
            run.onCleanup { try? FileManager.default.removeItem(at: marker) }
            let bars = PairProbes.currentBars()
            result.measurements["displays"] = bars.map(describe)
            guard bars.count == 2, let widest = bars.max(by: { $0.width < $1.width }),
                let other = bars.first(where: { $0.index != widest.index }),
                other.width.rounded() < widest.width.rounded()
            else {
                result.reason =
                    "G13 needs two displays of different widths, and \(bars.count) "
                    + (bars.count == 2 ? "of one width are connected" : "are connected")
                return result
            }
            if let hidden = bars.first(where: { !PairProbes.menuBarShown($0) }) {
                result.reason = "the \(hidden.name)'s menu bar is not on screen"
                return result
            }
            do {
                guard let items = await RoomProbes.makeItems(run, into: &result, titles: titles) else { return result }
                items["I"]?.button?.title = ""
                items["I"]?.button?.image = ReadingProbes.redSquare()
                RoomProbes.apply(PairProbes.shown, to: items)
                let helper = try await run.helper()
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                if !RoomProbes.helperLeftOfAll(titles) {
                    _ = try await helper.send("remove H")
                    _ = try await helper.send("blueitem H")
                    await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                }
                guard RoomProbes.helperLeftOfAll(titles) else {
                    result.reason = "Accessibility did not show the helper's item left of the probe's items"
                    return result
                }
                let session = PairProbes.Session(
                    run: run, items: items, bars: bars, marker: marker, gate: name, promptWait: promptWait,
                    deadline: deadline, promptSound: true)
                // Held until the run's clean-up pops it, so that an asking window never outlives the run.
                run.onCleanup { session.promptWindow?.close() }
                // The samples are worked out on the widest display's bar, so the run starts there (R1.b).
                guard PairProbes.onBar(widest, session) else {
                    result.reason =
                        "the probe's items are not on the widest display's menu bar; click a window on that display, "
                        + "then run G13 again"
                    return result
                }
                let measured = await measure(session, widest: widest, other: other, onlyWidest: onlyWidest)
                result.measurements.merge(measured.record) { _, new in new }
                grade(
                    &result, measured.outcomes, bars: bars, widest: widest.index, phases: onlyWidest ? 1 : 2,
                    failure: measured.failure)
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        // MARK: - Samples

        /// The samples for an icon whose window starts `iconX` points from the left edge of the bar in use, with the front
        /// app's own menu ending at `nameEnd` (D2). `divider` and `kept` are NookBar's spanning pair for the displays.
        ///
        /// - B0: the pair with F at 0 pt, as NookBar's own pair would be with an idle third item.
        /// - K+, K0, K-: one pair whose extension is shortened so that the divider would start `controlOffset` right of
        ///   the app's name, then the same pair with F as long as it takes for the divider to start where the name ends,
        ///   and `controlOffset` left of that (R2). Left out while the app's name is unknown.
        /// - T600 down to T20: the pair with F at each of `fillerLengths`, the longest first (R3).
        /// - Tb120: both pairs long with F at 120 pt, as with items in Always hidden.
        /// - H0: Hidden shown and Always hidden collapsed, F at 0 pt.
        /// - T800: F longer than half the narrowest bar. X850: a longer extension and no F, the other way to add length
        ///   (finding 38 says the narrowest bar drops that pair).
        static func candidates(iconX: Double, nameEnd: Double?, divider: Double, kept: Double) -> [Candidate] {
            func hidden(_ right: Double, filler: Double) -> RoomProbes.Lengths {
                RoomProbes.Lengths(
                    hiddenDivider: CGFloat(divider), hiddenExtension: CGFloat(right), alwaysHiddenDivider: 1,
                    alwaysHiddenExtension: 0, filler: CGFloat(filler))
            }
            var list = [Candidate(name: "B0", lengths: hidden(kept, filler: 0), visibility: .collapsed)]
            if let nameEnd {
                // Where the divider would start with F at 0 pt and an extension `right` points long, by NookBar's rule.
                func dividerStart(extension right: Double) -> Double {
                    HiddenFiller.dividerStart(iconX: iconX, dividerLength: divider, extensionLength: right, filler: 0)
                }
                let wanted = (dividerStart(extension: 0) - (nameEnd + controlOffset)).rounded(.down)
                let right = min(kept, max(shortestControl, wanted))
                let start = dividerStart(extension: right)
                list.append(Candidate(name: "K+", lengths: hidden(right, filler: 0), visibility: .collapsed))
                list.append(
                    Candidate(
                        name: "K0", lengths: hidden(right, filler: max(0, start - nameEnd)), visibility: .collapsed))
                list.append(
                    Candidate(
                        name: "K-", lengths: hidden(right, filler: max(0, start - nameEnd + controlOffset)),
                        visibility: .collapsed))
            }
            // The longest first: run 2 saw the icon move 22 s into a phase, at T200, as the screen capture indicator came,
            // and a long F that moved it would now show within the first seconds instead.
            for filler in fillerLengths.reversed() {
                list.append(
                    Candidate(
                        name: "T\(Int(filler))", lengths: hidden(kept, filler: filler), visibility: .collapsed,
                        graded: true))
            }
            list.append(
                Candidate(
                    name: "Tb120",
                    lengths: RoomProbes.Lengths(
                        hiddenDivider: CGFloat(divider), hiddenExtension: CGFloat(kept),
                        alwaysHiddenDivider: CGFloat(divider), alwaysHiddenExtension: CGFloat(kept), filler: 120),
                    visibility: .collapsed))
            var hiddenShown = ZoneVisibility.collapsed
            hiddenShown.show(.hidden)
            list.append(
                Candidate(
                    name: "H0",
                    lengths: RoomProbes.Lengths(
                        hiddenDivider: PairProbes.shown.hiddenDivider, hiddenExtension: 0,
                        alwaysHiddenDivider: CGFloat(divider), alwaysHiddenExtension: CGFloat(kept)),
                    visibility: hiddenShown))
            // The two that may unsettle the bar go last, so that they carry nothing into the others (finding 41).
            list.append(Candidate(name: "T800", lengths: hidden(kept, filler: 800), visibility: .collapsed))
            list.append(Candidate(name: "X850", lengths: hidden(850, filler: 0), visibility: .collapsed))
            return list
        }

        /// Where the Hidden divider's window would start if it fitted, for an icon whose window starts at `iconX`: left
        /// of the windows of F and HE, the « and its own window (finding 43), by NookBar's own rule.
        static func wouldStart(iconX: Double, _ lengths: RoomProbes.Lengths) -> Double {
            HiddenFiller.dividerStart(
                iconX: iconX, dividerLength: Double(lengths.hiddenDivider),
                extensionLength: Double(lengths.hiddenExtension), filler: Double(lengths.filler))
        }

        // MARK: - Phases

        /// Both phases, the widest display first, then the widest made the one in use again with `switchSample` collapsed.
        private static func measure(
            _ session: PairProbes.Session, widest: PairProbes.Bar, other: PairProbes.Bar, onlyWidest: Bool
        ) async -> (record: [String: Any], outcomes: [Outcome], failure: String?) {
            var phases: [[String: Any]] = []
            var outcomes: [Outcome] = []
            var failure: String?
            var candidates: [Candidate] = []
            let pair = CollapsedLength().pair(forWidths: session.bars.map(\.width))
            for bar in onlyWidest ? [widest] : [widest, other] {
                var phase: [String: Any] = ["inUse": bar.index]
                if bar.index != widest.index {
                    // Every zone shown for the switch, as in G11: long items left the icon among other apps' items.
                    RoomProbes.apply(PairProbes.shown, to: session.items)
                    try? await Task.sleep(for: .milliseconds(600))
                    guard deadline - (session.clock.now - session.started) >= promptWait + afterPrompt else {
                        failure = "out of time before the display switch"
                        phases.append(phase)
                        break
                    }
                    session.promptWait = promptWait
                    let move = await PairProbes.makeInUse(bar, session)
                    phase["switch"] = move.record
                    guard move.moved else {
                        failure = "display switch failed"
                        phases.append(phase)
                        break
                    }
                    RoomProbes.apply(PairProbes.shown, to: session.items)
                    phase["allOnTarget"] = await PairProbes.waitUntil(.seconds(3)) { PairProbes.onBar(bar, session) }
                }
                guard PairProbes.iconOn(bar, session) else {
                    failure = "the display in use is not the \(bar.name)'s"
                    phases.append(phase)
                    break
                }
                session.calibration = [:]
                let all = await sample(
                    Candidate(name: "all-shown", lengths: PairProbes.shown, visibility: .allShown), inUse: bar, session,
                    widest: widest, shownButtons: [], settleFirst: false)
                session.calibration = all.bars
                phase["calibration"] = all.record
                // With every zone shown the icon has to show on both bars and the helper's item on the widest, or no
                // later picture can be graded. A narrower bar that is full shows no helper item even then (run 1 of
                // 2026-11-24: the built-in bar drew its « beside the notch instead); it is judged on its icon alone.
                if let blind = session.bars.first(where: { all.bars[$0.index]?.red == nil }) {
                    failure = "the \(blind.name) shows no icon with every zone shown"
                } else if all.bars[widest.index]?.blue == nil {
                    failure = "the \(widest.name) shows no helper item with every zone shown"
                }
                phase["helperShownOn"] = session.bars.filter { all.bars[$0.index]?.blue != nil }.map(\.index)
                if failure != nil {
                    phases.append(phase)
                    break
                }
                if bar.index == widest.index {
                    let iconX = iconMinX(on: bar, session)
                    let menus = frontMenus(on: bar)
                    candidates = Self.candidates(
                        iconX: iconX, nameEnd: menus.nameEnd, divider: pair.dividerLength, kept: pair.extensionLength
                    ).filter { !onlyWidest || shortList.contains($0.name) }
                    let geometry: [String: Any] = [
                        "iconX": iconX, "nameEnd": menus.nameEnd ?? NSNull(), "menusEnd": menus.menusEnd ?? NSNull(),
                        "divider": pair.dividerLength, "kept": pair.extensionLength,
                        "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? NSNull(),
                    ]
                    phase["geometry"] = geometry
                }
                var samples: [[String: Any]] = []
                var phaseOutcomes: [Outcome] = []
                var measured: [Candidate] = []
                var relaid: [[String: Any]] = []
                var shownButtons = all.buttons
                var shownIconX = iconMinX(on: bar, session)
                for candidate in candidates {
                    if session.timedOut {
                        failure = "timed out"
                    } else if !PairProbes.iconOn(bar, session) {
                        failure = "the display in use changed during the \(bar.name)'s phase"
                    }
                    if failure != nil { break }
                    var reading = await sample(
                        candidate, inUse: bar, session, widest: widest, shownButtons: shownButtons)
                    // The bar in use was laid out anew since this phase read every zone shown, as when a system item
                    // comes or goes: in run 2 of 2026-11-24 the screen capture indicator came and three other apps'
                    // items changed sides of the probe's icon. The pictures are then graded against a new reading with
                    // every zone shown, and the sample before, perhaps read in the middle of the change, is taken again.
                    if let now = reading.shownIconX, abs(now - shownIconX) > PairProbes.inPlace,
                        relaid.count < maximumRecalibrations
                    {
                        let again = await sample(
                            Candidate(name: "all-shown", lengths: PairProbes.shown, visibility: .allShown), inUse: bar,
                            session, widest: widest, shownButtons: [], settleFirst: false)
                        session.calibration = again.bars
                        shownButtons = again.buttons
                        let iconX = iconMinX(on: bar, session)
                        relaid.append([
                            "before": candidate.name, "iconXWas": shownIconX, "iconX": iconX,
                            "calibration": again.record,
                        ])
                        shownIconX = iconX
                        if let previous = measured.last {
                            let retaken = await sample(
                                previous, inUse: bar, session, widest: widest, shownButtons: shownButtons)
                            samples[samples.count - 1] = retaken.record.merging(["takenAgain": true]) { _, new in new }
                            phaseOutcomes[phaseOutcomes.count - 1] = retaken.outcome
                        }
                        reading = await sample(
                            candidate, inUse: bar, session, widest: widest, shownButtons: shownButtons)
                    }
                    samples.append(reading.record)
                    phaseOutcomes.append(reading.outcome)
                    measured.append(candidate)
                }
                outcomes.append(contentsOf: phaseOutcomes)
                phase["relaid"] = relaid
                phase["samples"] = samples
                phases.append(phase)
                if failure != nil { break }
            }
            // The switch back runs with a filler sample collapsed, so that it shows how long the windows read out of
            // order and whether the icon stays in place on both bars (R1).
            var back: [String: Any] = [:]
            if failure == nil, !PairProbes.iconOn(widest, session) {
                let left = deadline - (session.clock.now - session.started) - .seconds(3)
                if left < shortestWait {
                    back = ["skipped": "out of time"]
                } else if let collapsed = candidates.first(where: { $0.name == switchSample })?.lengths {
                    session.promptWait = min(promptWait, left)
                    RoomProbes.apply(collapsed, to: session.items)
                    try? await Task.sleep(for: .milliseconds(600))
                    back = await PairProbes.makeInUse(widest, session, expecting: collapsed).record
                    back["lengths"] = record(collapsed)
                    back["bars"] = await PairProbes.barsAfterSwitch(session)
                }
            }
            RoomProbes.apply(PairProbes.shown, to: session.items)
            try? await Task.sleep(for: .milliseconds(600))
            try? FileManager.default.removeItem(at: session.marker)
            let record: [String: Any] = [
                "widestDisplay": widest.index, "phases": phases, "failure": failure ?? NSNull(), "backToStart": back,
                "endedOnWidestDisplay": PairProbes.iconOn(widest, session), "prompts": session.prompts,
                "pair": ["divider": pair.dividerLength, "extension": pair.extensionLength],
                "seconds": PairProbes.seconds(session.clock.now - session.started),
            ]
            return (record, outcomes, failure)
        }

        // MARK: - One sample

        /// Every zone shown for 300 ms, the lengths set, 600 ms, then the reads, as in G11. `shownButtons` are
        /// MenuBarAgent's buttons with every zone shown in this phase.
        private static func sample(
            _ candidate: Candidate, inUse: PairProbes.Bar, _ session: PairProbes.Session, widest: PairProbes.Bar,
            shownButtons: [[String: Any]], settleFirst: Bool = true
        ) async -> Reading {
            var shownIconX: Double?
            if settleFirst {
                RoomProbes.apply(PairProbes.shown, to: session.items)
                try? await Task.sleep(for: .milliseconds(300))
                shownIconX = iconMinX(on: inUse, session)
            }
            RoomProbes.apply(candidate.lengths, to: session.items)
            try? await Task.sleep(for: .milliseconds(600))
            let frames = PairProbes.controlFrames(session.items)
            let report = ControlCheck.check(
                frames, visibility: candidate.visibility,
                expecting: PairProbes.expectation(candidate.lengths, inUseWidth: inUse.width, session))
            let controllerClean = report.placement == .inOrder && report.dropped == nil
            let fillerWindow = session.items["F"]?.button?.window
            let extensionWindow = session.items["HE"]?.button?.window
            let fillerDrawn = fillerWindow?.occlusionState.contains(.visible) ?? false
            let extensionDrawn = extensionWindow?.occlusionState.contains(.visible) ?? false
            let fillerGap = fillerWindow.flatMap { filler in
                extensionWindow.map { Double($0.frame.minX - filler.frame.maxX) }
            }
            // F or the extension out of view tells nothing; both drawn, F has to meet the extension's left edge (R3).
            let fillerInPlace =
                !fillerDrawn || !extensionDrawn || fillerGap.map { abs($0) <= PairProbes.inPlace } ?? false
            let buttons = agentButtons(session.bars)
            let new = newButtons(buttons, since: shownButtons)
            let menus = frontMenus(on: inUse)
            var bars: [Int: PairProbes.BarReading] = [:]
            for bar in session.bars {
                guard let image = try? await SCScreenshotManager.captureImage(in: bar.rect) else { continue }
                let file = "\(session.gate)-\(inUse.index)-\(candidate.name)-display\(bar.index).png"
                try? ReadingProbes.png(image)?.write(to: session.run.folder.appending(path: file))
                let (red, blue) = PairProbes.squares(in: image, width: Double(bar.rect.width))
                bars[bar.index] = PairProbes.reading(red: red, blue: blue, against: session.calibration[bar.index])
            }
            var barRecords: [String: Any] = [:]
            for (index, reading) in bars { barRecords["display\(index)"] = reading.record }
            // The place the divider would start at means something on the widest display's bar with Hidden collapsed.
            let hiddenCollapsed = !candidate.visibility.isShown(.hidden)
            let start =
                inUse.index == widest.index && hiddenCollapsed
                ? wouldStart(iconX: iconMinX(on: inUse, session), candidate.lengths) : nil
            // Hiding can be told only where the helper's square showed with every zone shown.
            let judged = session.bars.map(\.index).filter { session.calibration[$0]?.blue != nil }
            let record: [String: Any] = [
                "name": candidate.name, "lengths": Self.record(candidate.lengths), "wouldStart": start ?? NSNull(),
                "bars": barRecords, "windows": windows(session),
                "placement": "\(report.placement)", "dropped": report.dropped.map { $0.rawValue } ?? NSNull(),
                "setAside": report.setAside.map(\.rawValue), "hiddenMayShow": report.hiddenMayShow,
                "controllerClean": controllerClean, "fillerDrawn": fillerDrawn,
                "fillerGapToExtension": fillerGap ?? NSNull(),
                "helperListed": ProbeEvents.ownFrames()[ReadingProbes.helperItem] != nil, "buttons": buttons,
                "agentItems": agentItems(session.bars),
                "newButtonsOn": new, "hidesJudgedOn": judged, "nameEnd": menus.nameEnd ?? NSNull(),
                "menusEnd": menus.menusEnd ?? NSNull(),
                "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? NSNull(),
            ]
            let outcome = Outcome(
                name: candidate.name, graded: candidate.graded, inUse: inUse.index, judged: judged,
                hides: !judged.isEmpty && judged.allSatisfy { bars[$0]?.blueGone == true },
                redStays: bars.count == session.bars.count && bars.values.allSatisfy(\.redInPlace), newButtons: new,
                clean: controllerClean && fillerInPlace)
            return Reading(record: record, bars: bars, buttons: buttons, outcome: outcome, shownIconX: shownIconX)
        }

        /// The six lengths of a sample, by item title.
        private static func record(_ lengths: RoomProbes.Lengths) -> [String: Double] {
            lengths.record.merging(["F": Double(lengths.filler)]) { _, new in new }
        }

        /// The six windows as AppKit gives them, by item title: where each starts, how wide it is, whether it is drawn
        /// and on, and the display it is on.
        private static func windows(_ session: PairProbes.Session) -> [String: Any] {
            var record: [String: Any] = [:]
            for title in titles {
                guard let item = session.items[title] else { continue }
                let window = item.button?.window
                let frame = window?.frame ?? .zero
                let number = PairProbes.screenNumber(window)
                let facts: [String: Any] = [
                    "minX": Double(frame.minX), "width": Double(frame.width),
                    "drawn": window?.occlusionState.contains(.visible) ?? false, "visible": item.isVisible,
                    "display": session.bars.first { $0.number == number }?.index ?? NSNull(),
                ]
                record[title] = facts
            }
            return record
        }

        /// Where the icon's window starts, in points from `bar`'s left edge.
        private static func iconMinX(on bar: PairProbes.Bar, _ session: PairProbes.Session) -> Double {
            Double((session.items["I"]?.button?.window?.frame.minX ?? 0) - bar.rect.minX)
        }

        // MARK: - Other apps' menus and buttons

        /// Where the front app's own menu, the one that carries its name, and its last menu end, in points from `bar`'s
        /// left edge; nil for what Accessibility does not give on that bar. Frames only, never a title.
        static func frontMenus(on bar: PairProbes.Bar) -> (nameEnd: Double?, menusEnd: Double?) {
            guard let app = NSWorkspace.shared.frontmostApplication else { return (nil, nil) }
            let application = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(application, 0.5)
            guard let menuBar = ProbeMenuBar.element(application, kAXMenuBarAttribute) else { return (nil, nil) }
            let frames = ProbeMenuBar.elements(menuBar, kAXChildrenAttribute).compactMap(ProbeMenuBar.frame)
                .filter { $0.width > 0 && bar.rect.contains(CGPoint(x: $0.midX, y: $0.midY)) }
                .sorted { $0.minX < $1.minX }
            // The first menu is the Apple menu, the second the app's own.
            let nameEnd = frames.count > 1 ? Double(frames[1].maxX - bar.rect.minX) : nil
            return (nameEnd, frames.map { Double($0.maxX - bar.rect.minX) }.max())
        }

        /// MenuBarAgent's buttons in view, its « and » among them, each with the display whose bar it is on, where it
        /// starts from that bar's left edge and the identifier MenuBarAgent gives it (findings 26, 40 and 43).
        static func agentButtons(_ bars: [PairProbes.Bar]) -> [[String: Any]] {
            ProbeMenuBar.items(ofBundles: [PairProbes.menuBarAgent]).compactMap { reading in
                guard reading.role == "AXButton", let frame = reading.frame, (14...24).contains(frame.width),
                    let bar = bars.first(where: { $0.rect.contains(CGPoint(x: frame.midX, y: frame.midY)) })
                else { return nil }
                return [
                    "display": bar.index, "x": Double(frame.minX - bar.rect.minX), "width": Double(frame.width),
                    "identifier": reading.identifier ?? "",
                ]
            }
        }

        /// Every item of MenuBarAgent's that Accessibility puts on a bar, as display, start from that bar's left edge and
        /// width: the clock and the screen capture indicator are among them, so a system item that comes or goes during
        /// a phase shows here. Frames only.
        static func agentItems(_ bars: [PairProbes.Bar]) -> [[Double]] {
            ProbeMenuBar.items(ofBundles: [PairProbes.menuBarAgent]).compactMap { reading in
                guard let frame = reading.frame,
                    let bar = bars.first(where: { $0.rect.contains(CGPoint(x: frame.midX, y: frame.midY)) })
                else { return nil }
                return [Double(bar.index), Double(frame.minX - bar.rect.minX), Double(frame.width)]
            }
        }

        /// The displays whose bar shows more of MenuBarAgent's buttons of one identifier than it did with every zone
        /// shown: a button the sample's lengths called up.
        static func newButtons(_ buttons: [[String: Any]], since shown: [[String: Any]]) -> [Int] {
            func counts(_ list: [[String: Any]]) -> [String: Int] {
                var counts: [String: Int] = [:]
                for button in list {
                    guard let display = button["display"] as? Int else { continue }
                    counts["\(display)|\(button["identifier"] as? String ?? "")", default: 0] += 1
                }
                return counts
            }
            let before = counts(shown)
            var displays: Set<Int> = []
            for (key, count) in counts(buttons) where count > before[key, default: 0] {
                if let display = key.split(separator: "|").first.flatMap({ Int($0) }) { displays.insert(display) }
            }
            return displays.sorted()
        }

        /// One display for the result file: its bar, and its notch from the bar's left edge when it has one.
        private static func describe(_ bar: PairProbes.Bar) -> [String: Any] {
            var record: [String: Any] = [
                "index": bar.index, "width": bar.width, "builtIn": bar.builtIn, "bar": ProbeValues.rectangle(bar.rect),
                "onScreen": PairProbes.menuBarShown(bar),
            ]
            if let left = bar.screen.auxiliaryTopLeftArea, let right = bar.screen.auxiliaryTopRightArea {
                record["notch"] = [
                    Double(left.maxX - bar.screen.frame.minX), Double(right.minX - bar.screen.frame.minX),
                ]
            }
            return record
        }

        // MARK: - The verdict

        /// R2 and R3: a filler sample passes when, in both phases, every bar that showed the helper's blue square with
        /// every zone shown loses it, both bars keep the red one in place, no bar gains a MenuBarAgent button, and the
        /// bar in use reads clean. The verdict is yes only when the controls behaved too: with the widest display in
        /// use, K+ called up a button on its bar and K- did not. Accessibility lists MenuBarAgent's buttons for the bar
        /// in use only (run 1 of 2026-11-24), so the other bar's « shows in its pictures alone.
        private static func grade(
            _ result: inout ProbeResult, _ outcomes: [Outcome], bars: [PairProbes.Bar], widest: Int, phases: Int,
            failure: String?
        ) {
            var order: [String] = []
            var byName: [String: [Outcome]] = [:]
            for outcome in outcomes {
                if byName[outcome.name] == nil { order.append(outcome.name) }
                byName[outcome.name, default: []].append(outcome)
            }
            func passes(_ outcome: Outcome) -> Bool {
                outcome.hides && outcome.redStays && outcome.newButtons.isEmpty && outcome.clean
            }
            // A sample counts once every phase of the gate read it.
            let complete = order.filter { byName[$0]?.count == phases }
            let graded = complete.filter { byName[$0]?.first?.graded == true }
            let passing = graded.filter { byName[$0]?.allSatisfy(passes) == true }
            let hiding = graded.filter { byName[$0]?.allSatisfy(\.hides) == true }
            result.measurements["candidates"] = order.map { name -> [String: Any] in
                let phases = byName[name] ?? []
                return [
                    "name": name, "graded": phases.first?.graded ?? false, "passes": passing.contains(name),
                    "phases": phases.map { outcome -> [String: Any] in
                        [
                            "inUse": outcome.inUse, "hides": outcome.hides, "hidesJudgedOn": outcome.judged,
                            "redStays": outcome.redStays,
                            "newButtonsOn": outcome.newButtons, "clean": outcome.clean,
                        ]
                    },
                ]
            }
            func onWidest(_ name: String) -> Outcome? { byName[name]?.first { $0.inUse == widest } }
            let plus = onWidest("K+")?.newButtons.contains(widest)
            let minus = onWidest("K-")?.newButtons.contains(widest)
            let controlsHold = plus == true && minus == false
            let controlRecord: [String: Any] = [
                "plusCallsButton": plus ?? NSNull(), "minusCallsButton": minus ?? NSNull(), "hold": controlsHold,
            ]
            result.measurements["controls"] = controlRecord
            if let failure {
                result.verdict = .error
                result.reason = failure
                return
            }
            let controls =
                switch (plus, minus) {
                case (true?, false?): "K+ drew a MenuBarAgent button on the widest bar and K- did not"
                case (true?, true?): "K- still drew a MenuBarAgent button on the widest bar"
                case (false?, _): "the control K+ drew no « on the widest bar"
                default: "the controls were not measured"
                }
            // A bar with no room for the helper's item could not show whether a sample hides it: the reason names it (R3.c).
            let blind = bars.filter { bar in outcomes.contains { !$0.judged.contains(bar.index) } }.map(\.name)
            let unjudged =
                blind.isEmpty
                ? ""
                : "; hiding was not judged on the " + blind.joined(separator: " and the ")
                    + ", which showed no helper item with every zone shown"
            let names = "; passing: " + (passing.isEmpty ? "none" : passing.joined(separator: ", ")) + unjudged
            if controlsHold, !passing.isEmpty {
                result.verdict = .yes
                result.reason = "a third item keeps the « away and the bars hide the items: " + controls + names
            } else if !hiding.isEmpty {
                result.verdict = .partial
                result.reason =
                    "a third item hides the items (" + hiding.joined(separator: ", ") + "), but "
                    + controls
                    + names
            } else {
                result.verdict = .no
                result.reason = "no filler sample hid the items in both phases; " + controls + unjudged
            }
        }
    }
#endif
