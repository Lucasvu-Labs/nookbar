#if DEBUG
    import AppKit
    import NookBarCore
    import NookBarPlatform
    import NookBarUI
    import ScreenCaptureKit

    /// G14 (`SPEC-FURL-2026-11-24-005` T0): whether `-[NSStatusItem _setInternalItemPadding:]` trims the 16 pt outer
    /// margin off NookBar's five zone control items while shown (`length = 1 pt` -> `1 pt` window, `length = 9 pt` ->
    /// `9 pt` window), leaves every window drawn, visible and listed by Accessibility in left-to-right order, and
    /// restores the 16 pt outer margin on collapse (`1200 / filler / 700` -> `1216 / filler+16 / 716 pt`) across 20
    /// cycles plus 5 helper-churn cycles without misplacing any item, writing defaults keys or drawing MenuBarAgent's
    /// « on either connected display's menu bar. It posts no event and activates no app.
    enum MarginProbes {
        static let plainCycles = 20
        static let churnCycles = 5
        static let deadline: TimeInterval = 140
        static let titles = RoomProbes.order.map(\.title)
        static let controlTitles = RoomProbes.order.filter { $0.control != .icon }.map(\.title)

        static func trimWhileShown(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G14", verdict: .error, reason: "")
            let started = Date()
            let nookBarKeysBefore = NookBarDefaults.keys()
            let trimmer = StatusItemMarginTrimmer()
            result.measurements["trimmerAvailable"] = trimmer.isAvailable
            guard trimmer.isAvailable else {
                result.verdict = .no
                result.reason = "NSStatusItem does not expose _setInternalItemPadding: with signature v@:d"
                return result
            }

            let bars = PairProbes.currentBars()
            result.measurements["displays"] = bars.map { bar -> [String: Any] in
                [
                    "index": bar.index, "width": bar.width, "builtIn": bar.builtIn,
                    "bar": ProbeValues.rectangle(bar.rect), "onScreen": PairProbes.menuBarShown(bar),
                ]
            }
            if let hidden = bars.first(where: { !PairProbes.menuBarShown($0) }) {
                result.reason = "the \(hidden.name)'s menu bar is not on screen"
                return result
            }

            do {
                guard let items = await RoomProbes.makeItems(run, into: &result, titles: titles) else { return result }
                items["I"]?.button?.title = ""
                items["I"]?.button?.image = ReadingProbes.redSquare()

                // Baseline untrimmed shown state: AD=1, AE=0, HD=9, F=0, HE=0 (57 pt Hidden cluster).
                setUntrimmedShown(items, trimmer: trimmer, hiddenDividerLength: 9)
                try? await Task.sleep(for: .milliseconds(350))

                let helper = try await run.helper()
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                if !RoomProbes.helperLeftOfAll(titles) {
                    _ = try await helper.send("remove H")
                    _ = try await helper.send("blueitem H")
                    await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                }
                guard RoomProbes.helperLeftOfAll(titles) else {
                    result.reason = "Accessibility did not show the helper's item left of the probe's six items"
                    return result
                }

                try? await Task.sleep(for: .milliseconds(300))
                let untrimmedFrames = PairProbes.controlFrames(items)
                let baselineChevrons = chevronBars(in: bars)
                let untrimmedBars = await captureBars(bars, prefix: "G14-shown-untrimmed", calibration: nil, in: run)
                result.measurements["untrimmedShownFrames"] = describeFrames(untrimmedFrames)
                result.measurements["untrimmedShownBars"] = describeBars(untrimmedBars)
                result.measurements["baselineChevronBars"] = baselineChevrons

                // Trimmed shown state (1 pt each, lines off): length = 1 BEFORE setTrimmed(true).
                setTrimmedShown(items, trimmer: trimmer, hiddenDividerLength: 1)
                try? await Task.sleep(for: .milliseconds(400))
                let trimmedFrames = PairProbes.controlFrames(items)
                let trimmedReport = ControlCheck.check(trimmedFrames, visibility: .allShown)
                let trimmedBars = await captureBars(bars, prefix: "G14-shown-trimmed", calibration: nil, in: run)
                let axFrames = ProbeEvents.ownFrames()
                result.measurements["trimmedShownFrames"] = describeFrames(trimmedFrames)
                result.measurements["trimmedShownBars"] = describeBars(trimmedBars)
                result.measurements["trimmedShownPlacement"] = "\(trimmedReport.placement)"
                result.measurements["trimmedFillerInPlace"] = trimmedReport.fillerInPlace
                result.measurements["trimmedAccessibilityFrames"] = describeAX(axFrames)

                if let problem = checkTrimmedShown(trimmedFrames, report: trimmedReport, axFrames: axFrames) {
                    restoreItems(items, trimmer: trimmer)
                    result.verdict = .no
                    result.reason = problem
                    return result
                }

                // Trimmed lined state (HD = 9 pt, others = 1 pt): verifies 9 pt window width for R2.b.
                setTrimmedShown(items, trimmer: trimmer, hiddenDividerLength: 9)
                try? await Task.sleep(for: .milliseconds(300))
                let linedFrames = PairProbes.controlFrames(items)
                result.measurements["trimmedLinedFrames"] = describeFrames(linedFrames)
                if let hd = linedFrames[.hiddenDivider], !hd.drawn || abs(hd.frame.width - 9.0) > 1.0 {
                    restoreItems(items, trimmer: trimmer)
                    result.verdict = .no
                    result.reason =
                        "trimmed 9 pt hidden-divider window was \(hd.frame.width) pt wide (drawn=\(hd.drawn))"
                    return result
                }

                // Compute collapsed pair and Connected displays' metrics for HiddenFiller.
                let pair = CollapsedLength().pair(forWidths: bars.map(\.width))
                let displayMetrics = NSScreen.screens.map(DisplayMetrics.init)
                result.measurements["collapsedPair"] = [
                    "divider": pair.dividerLength, "extension": pair.extensionLength,
                ]

                // Calibration for collapsed comparisons uses trimmed-shown squares so redInPlace checks exact icon stability.
                let calibration = trimmedBars
                let totalCycles = plainCycles + churnCycles
                var cycleRecords: [[String: Any]] = []
                var failure: String?

                for index in 0..<totalCycles {
                    let number = index + 1
                    guard Date().timeIntervalSince(started) < deadline else {
                        failure = "G14 ran out of time after \(index) cycles"
                        break
                    }
                    let churn = index >= plainCycles
                    setTrimmedShown(items, trimmer: trimmer, hiddenDividerLength: 1)
                    try? await Task.sleep(for: .milliseconds(150))
                    if churn {
                        _ = try await helper.send("blueitem C\(number)")
                        try? await Task.sleep(for: .milliseconds(350))
                        _ = try await helper.send("remove C\(number)")
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                    let shownFrames = PairProbes.controlFrames(items)
                    let shownCheck = ControlCheck.check(shownFrames, visibility: .allShown)
                    guard shownCheck.placement == .inOrder, shownCheck.fillerInPlace else {
                        failure =
                            "cycle \(number) (churn=\(churn)): shown check was \(shownCheck.placement), "
                            + "fillerInPlace=\(shownCheck.fillerInPlace)"
                        cycleRecords.append([
                            "cycle": number, "churn": churn, "shownFrames": describeFrames(shownFrames),
                        ])
                        break
                    }

                    // Collapse: untrim FIRST so no item transiently hits 0 pt, then apply spanning pair + HiddenFiller.
                    let fillerLength: Double
                    if let iconFrame = shownFrames[.icon]?.frame {
                        fillerLength = HiddenFiller.length(icon: iconFrame, displays: displayMetrics, pair: pair)
                    } else {
                        fillerLength = 0
                    }
                    setCollapsed(items, trimmer: trimmer, pair: pair, fillerLength: fillerLength)
                    try? await Task.sleep(for: .milliseconds(350))

                    let collapsedFrames = PairProbes.controlFrames(items)
                    let inUseWidth = items["I"]?.button?.window?.screen.map { Double($0.frame.width) } ?? 0
                    let widestWidth = bars.map(\.width).max() ?? inUseWidth
                    let expectation = ControlCheck.Expectation(
                        lengths: [
                            .alwaysHiddenDivider: pair.dividerLength,
                            .alwaysHiddenExtension: pair.extensionLength,
                            .hiddenDivider: pair.dividerLength,
                            .hiddenFiller: fillerLength,
                            .hiddenExtension: pair.extensionLength,
                        ],
                        narrowerBar: inUseWidth.rounded() < widestWidth.rounded())
                    let collapsedCheck = ControlCheck.check(
                        collapsedFrames, visibility: .collapsed, expecting: expectation)
                    let chevrons = chevronBars(in: bars)
                    let newChevrons = chevrons.filter { !baselineChevrons.contains($0) }

                    var record: [String: Any] = [
                        "cycle": number,
                        "churn": churn,
                        "fillerLength": fillerLength,
                        "collapsedPlacement": "\(collapsedCheck.placement)",
                        "dropped": collapsedCheck.dropped?.rawValue ?? NSNull(),
                        "fillerDropped": collapsedCheck.fillerDropped,
                        "chevronBars": chevrons,
                    ]

                    guard collapsedCheck.placement == .inOrder, collapsedCheck.dropped == nil,
                        !collapsedCheck.fillerDropped
                    else {
                        failure =
                            "cycle \(number) (churn=\(churn)): collapsed check was \(collapsedCheck.placement), "
                            + "dropped=\(String(describing: collapsedCheck.dropped)), "
                            + "fillerDropped=\(collapsedCheck.fillerDropped)"
                        record["collapsedFrames"] = describeFrames(collapsedFrames)
                        cycleRecords.append(record)
                        break
                    }
                    guard newChevrons.isEmpty else {
                        failure = "cycle \(number) (churn=\(churn)): MenuBarAgent drew « on display \(newChevrons)"
                        record["collapsedFrames"] = describeFrames(collapsedFrames)
                        cycleRecords.append(record)
                        break
                    }

                    if number == 1 || number == 10 || number == plainCycles || number == totalCycles {
                        let captured = await captureBars(
                            bars, prefix: "G14-collapsed-c\(number)", calibration: calibration, in: run)
                        record["bars"] = describeBars(captured)
                        for bar in bars {
                            guard let sampleBar = captured[bar.index] else {
                                failure = "cycle \(number): no picture of display \(bar.index)'s menu bar"
                                break
                            }
                            if calibration[bar.index]?.blue != nil, !sampleBar.blueGone {
                                failure = "cycle \(number): helper's blue item still shows on display \(bar.index)"
                                break
                            }
                            if calibration[bar.index]?.red != nil, !sampleBar.redInPlace {
                                failure = "cycle \(number): icon's red square moved on display \(bar.index)"
                                break
                            }
                        }
                        if failure != nil {
                            cycleRecords.append(record)
                            break
                        }
                    }
                    cycleRecords.append(record)
                }

                restoreItems(items, trimmer: trimmer)
                try? await Task.sleep(for: .milliseconds(300))

                let addedKeys = NookBarDefaults.keys().subtracting(nookBarKeysBefore).sorted()
                result.measurements["cycles"] = cycleRecords
                result.measurements["cyclesDone"] = cycleRecords.count
                result.measurements["nookBarKeysAdded"] = addedKeys
                result.measurements["seconds"] = Date().timeIntervalSince(started)

                if let failure {
                    result.verdict = .no
                    result.reason = failure
                } else if !addedKeys.isEmpty {
                    result.verdict = .no
                    result.reason = "AppKit added defaults keys during G14: \(addedKeys)"
                } else {
                    result.verdict = .yes
                    result.reason =
                        "5 control windows trimmed to 1 pt edge to edge (Hidden cluster 3 pt vs 57 pt untrimmed), "
                        + "Accessibility listed all 6 items in order, and \(totalCycles) cycles (\(churnCycles) with "
                        + "churn) kept order, hid the helper item and drew no «"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        // MARK: - Helpers

        private static func setUntrimmedShown(
            _ items: [String: NSStatusItem], trimmer: StatusItemMarginTrimmer, hiddenDividerLength: CGFloat
        ) {
            for title in controlTitles {
                if let item = items[title] {
                    trimmer.setTrimmed(false, on: item)
                }
            }
            items["AD"]?.length = 1
            items["AE"]?.length = 0
            items["HD"]?.length = hiddenDividerLength
            items["F"]?.length = 0
            items["HE"]?.length = 0
        }

        private static func setTrimmedShown(
            _ items: [String: NSStatusItem], trimmer: StatusItemMarginTrimmer, hiddenDividerLength: CGFloat
        ) {
            items["AD"]?.length = 1
            items["AE"]?.length = 1
            items["HD"]?.length = hiddenDividerLength
            items["F"]?.length = 1
            items["HE"]?.length = 1
            for title in controlTitles {
                if let item = items[title] {
                    trimmer.setTrimmed(true, on: item)
                }
            }
        }

        private static func setCollapsed(
            _ items: [String: NSStatusItem], trimmer: StatusItemMarginTrimmer, pair: CollapsedPair, fillerLength: Double
        ) {
            for title in controlTitles {
                if let item = items[title] {
                    trimmer.setTrimmed(false, on: item)
                }
            }
            items["AD"]?.length = CGFloat(pair.dividerLength)
            items["AE"]?.length = CGFloat(pair.extensionLength)
            items["HD"]?.length = CGFloat(pair.dividerLength)
            items["F"]?.length = CGFloat(fillerLength)
            items["HE"]?.length = CGFloat(pair.extensionLength)
        }

        private static func restoreItems(_ items: [String: NSStatusItem], trimmer: StatusItemMarginTrimmer) {
            setUntrimmedShown(items, trimmer: trimmer, hiddenDividerLength: 1)
        }

        private static func checkTrimmedShown(
            _ frames: [ControlItem: ControlFrame], report: ControlCheck.Report, axFrames: [String: CGRect]
        ) -> String? {
            guard report.placement == .inOrder else {
                return "trimmed shown placement was \(report.placement)"
            }
            guard report.fillerInPlace else {
                return "trimmed shown fillerInPlace was false"
            }
            let ordered: [ControlItem] = [
                .alwaysHiddenDivider, .alwaysHiddenExtension, .hiddenDivider, .hiddenFiller, .hiddenExtension, .icon,
            ]
            for control in ordered where control != .icon {
                guard let item = frames[control] else { return "missing frame for \(control.rawValue)" }
                guard item.visible, item.drawn else {
                    return "\(control.rawValue) visible=\(item.visible) drawn=\(item.drawn) at 1 pt"
                }
                guard abs(item.frame.width - 1.0) <= 1.0 else {
                    return "\(control.rawValue) trimmed width was \(item.frame.width) pt instead of 1 pt"
                }
            }
            for (leftControl, rightControl) in zip(ordered, ordered.dropFirst()) {
                guard let left = frames[leftControl]?.frame, let right = frames[rightControl]?.frame else {
                    return "missing neighbour frame"
                }
                guard right.minX > left.minX else {
                    return
                        "\(leftControl.rawValue) minX \(left.minX) is not strictly left of \(rightControl.rawValue) \(right.minX)"
                }
                guard abs(left.maxX - right.minX) <= ControlCheck.tolerance else {
                    return
                        "\(leftControl.rawValue) maxX \(left.maxX) does not meet \(rightControl.rawValue) minX \(right.minX)"
                }
            }
            let orderedTitles = ["AD", "AE", "HD", "F", "HE", "I"]
            var axXs: [CGFloat] = []
            for title in orderedTitles {
                guard let rect = axFrames[RoomProbes.identifier(title)] else {
                    return "Accessibility omitted \(title) while trimmed to 1 pt"
                }
                axXs.append(rect.minX)
            }
            for (prev, next) in zip(axXs, axXs.dropFirst()) where prev > next + 0.5 {
                return "Accessibility minX order inverted while trimmed: \(axXs)"
            }
            if let helperRect = axFrames[ReadingProbes.helperItem], let firstX = axXs.first,
                helperRect.minX >= firstX
            {
                return "helper item minX \(helperRect.minX) was not left of AD \(firstX)"
            }
            return nil
        }

        private static func chevronBars(in bars: [PairProbes.Bar]) -> [Int] {
            ProbeMenuBar.items(ofBundles: [PairProbes.menuBarAgent]).compactMap { reading in
                guard reading.role == "AXButton", let frame = reading.frame, (14...24).contains(frame.width) else {
                    return nil
                }
                return bars.first { $0.rect.contains(CGPoint(x: frame.midX, y: frame.midY)) }?.index
            }
        }

        private static func captureBars(
            _ bars: [PairProbes.Bar], prefix: String, calibration: [Int: PairProbes.BarReading]?, in run: ProbeRun
        ) async -> [Int: PairProbes.BarReading] {
            var readings: [Int: PairProbes.BarReading] = [:]
            for bar in bars {
                guard let image = try? await SCScreenshotManager.captureImage(in: bar.rect) else { continue }
                let file = "\(prefix)-display\(bar.index).png"
                try? ReadingProbes.png(image)?.write(to: run.folder.appending(path: file))
                let (red, blue) = PairProbes.squares(in: image, width: Double(bar.rect.width))
                readings[bar.index] = PairProbes.reading(
                    red: red, blue: blue, against: calibration?[bar.index])
            }
            return readings
        }

        private static func describeFrames(_ frames: [ControlItem: ControlFrame]) -> [String: Any] {
            var out: [String: Any] = [:]
            for (control, item) in frames {
                out[control.rawValue] = [
                    "minX": item.frame.minX, "maxX": item.frame.maxX, "width": item.frame.width,
                    "drawn": item.drawn, "visible": item.visible,
                ]
            }
            return out
        }

        private static func describeBars(_ bars: [Int: PairProbes.BarReading]) -> [String: Any] {
            var out: [String: Any] = [:]
            for (index, reading) in bars {
                var entry = reading.record
                if let red = reading.red, let blue = reading.blue {
                    entry["redMinusBlueGap"] = red.span.lowerBound - blue.span.upperBound
                }
                out["display\(index)"] = entry
            }
            return out
        }

        private static func describeAX(_ axFrames: [String: CGRect]) -> [String: [Double]] {
            var out: [String: [Double]] = [:]
            for (key, rect) in axFrames where key.hasPrefix("nookbar.probe.") {
                out[key] = ProbeValues.rectangle(rect)
            }
            return out
        }
    }
#endif
