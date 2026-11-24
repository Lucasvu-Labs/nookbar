#if DEBUG
    import AppKit
    import NookBarCore
    import ScreenCaptureKit

    /// G11 (SPEC-FURL-2026-11-19-005): which lengths of NookBar's collapsed Hidden pair hide the items on its left on the
    /// menu bar of every display at once, whichever display is in use. NookBar's items have one length each, and each
    /// display's menu bar lays them out in its own room (finding 37); G10 measured the main display's bar only. It
    /// measures NookBar's own pair (C0, Pb, H), the spanning pair since SPEC-FURL-2026-11-22-002, beside G11's other
    /// pairs. Since SPEC-FURL-2026-11-24-004 NookBar puts a filler between that pair's two items while its windows are
    /// on the widest display: G11's samples are the pair alone, and G13 measures the pair with the filler.
    ///
    /// With two displays it makes G10's five items, the icon drawn as G7's red square, and the helper's blue item left of
    /// them, then measures two phases, one with each display in use, and makes the display in use at the start the one
    /// in use again with NookBar's pair collapsed. Each sample shows every zone for 300 ms, sets its lengths, waits
    /// 600 ms, and reads a picture of each display's menu bar, AppKit's five frames and Accessibility on the bar in use.
    /// It posts no event and activates no app (R3): only its own items' lengths change, and the owner makes a display the
    /// one in use with one click there when `G11-switch` and a window on that display ask for it (D2).
    enum PairProbes {
        /// The file `scripts/probes.sh` prints a prompt for, each time its line changes (D2).
        static let switchMarker = "G11-switch"
        /// G11's own deadline; the script gives the run 360 s when it names G11 (D5).
        static let deadline = Duration.seconds(300)
        static let maximumPrompts = 3
        /// How long the owner has for one click after a prompt (D2).
        static let promptWait = Duration.seconds(45)
        /// A red square within this many points of its place with every zone shown stays in place (R2).
        static let inPlace = 2.0
        /// The blue square back within this much of its gap to the red one with every zone shown means the pair took
        /// no room there: macOS dropped it (R2; with every zone shown the probe's four items leave a 90 pt gap).
        static let droppedMargin = 30.0
        /// The process whose 18 pt chevron button stands for items that do not fit on a menu bar (G10, finding 26).
        static let menuBarAgent = "com.apple.MenuBarAgent"
        /// The lengths with every zone shown, as NookBar sets them with lines on: Hidden's divider lined, extensions 0 pt.
        static let shown = RoomProbes.Lengths(
            hiddenDivider: 9, hiddenExtension: 0, alwaysHiddenDivider: 1, alwaysHiddenExtension: 0)

        /// One display's menu bar: its place in `NSScreen.screens`, its strip in Quartz points and its screen.
        struct Bar {
            let index: Int
            let rect: CGRect
            let screen: NSScreen

            var width: Double { Double(screen.frame.width) }
            var number: UInt32? {
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            }
            var builtIn: Bool { number.map { CGDisplayIsBuiltin($0) != 0 } ?? false }
            var name: String { (builtIn ? "built-in" : "external") + " bar" }
        }

        /// Where a picture of one bar shows a square, in points from the bar's left edge: its cells on a 2-pixel grid,
        /// how much of its box they fill, and how many other squares of that colour the picture holds.
        struct Square {
            let span: ClosedRange<Double>
            let matches: Int
            let fill: Double
            var others = 0

            var record: [String: Any] {
                [
                    "minX": span.lowerBound, "maxX": span.upperBound, "matches": matches, "fill": fill,
                    "others": others,
                ]
            }
        }

        /// What one bar's picture showed in one sample, graded against the same bar's picture with every zone shown.
        struct BarReading {
            var red: Square?
            var blue: Square?
            var blueGone: Bool
            var redInPlace: Bool
            var dropped: Bool

            var record: [String: Any] {
                [
                    "red": red?.record ?? NSNull(), "blue": blue?.record ?? NSNull(), "blueGone": blueGone,
                    "redInPlace": redInPlace, "dropped": dropped,
                ]
            }
        }

        /// One sample: its lengths, each bar's picture, and AppKit and Accessibility on the bar in use.
        struct Sample {
            let name: String
            let lengths: RoomProbes.Lengths
            var bars: [Int: BarReading] = [:]
            /// The five windows as AppKit gave them, which the order check read (R7 of SPEC-FURL-2026-11-20-001).
            var frames: [ControlItem: ControlFrame] = [:]
            var report: ControlCheck.Report?
            var helperListed = false
            var chevronOn: [Int] = []
            var menusEnd: Double?
            var front: String?

            /// R2's last criterion on the bar in use: the order right and no item dropped.
            var controllerClean: Bool { report.map { $0.placement == .inOrder && $0.dropped == nil } ?? false }

            var record: [String: Any] {
                var barRecords: [String: Any] = [:]
                for (index, reading) in bars { barRecords["display\(index)"] = reading.record }
                var frameRecords: [String: Any] = [:]
                for (control, frame) in frames {
                    frameRecords[control.rawValue] = [
                        "minX": frame.frame.minX, "width": frame.frame.width, "drawn": frame.drawn,
                        "visible": frame.visible,
                    ]
                }
                return [
                    "name": name, "lengths": lengths.record, "bars": barRecords, "frames": frameRecords,
                    "setAside": report?.setAside.map(\.rawValue) ?? [],
                    "placement": report.map { "\($0.placement)" } ?? NSNull(),
                    "dropped": report?.dropped.map { $0.rawValue } ?? NSNull(),
                    "hiddenMayShow": report?.hiddenMayShow ?? NSNull(), "controllerClean": controllerClean,
                    "helperListed": helperListed, "chevronOn": chevronOn, "menusEnd": menusEnd ?? NSNull(),
                    "front": front ?? NSNull(),
                ]
            }
        }

        /// What a run keeps between its phases.
        @MainActor
        final class Session {
            let run: ProbeRun
            let items: [String: NSStatusItem]
            let bars: [Bar]
            let marker: URL
            /// The gate the session measures for, which the asking window and the pictures of a switch are named after.
            let gate: String
            /// How long the owner has for one click after a prompt, which a gate may shorten for its last prompt, and how
            /// long the gate may run.
            var promptWait: Duration
            let deadline: Duration
            /// Whether a prompt also plays a sound; G11's prompts are silent, as they were when it was measured.
            let promptSound: Bool
            let clock = ContinuousClock()
            let started: ContinuousClock.Instant
            var prompts = 0
            /// The window asking the owner for a click, while one is shown.
            var promptWindow: NSWindow?
            /// Each bar's picture with every zone shown in the phase under way.
            var calibration: [Int: BarReading] = [:]

            init(
                run: ProbeRun, items: [String: NSStatusItem], bars: [Bar], marker: URL, gate: String = "G11",
                promptWait: Duration = PairProbes.promptWait, deadline: Duration = PairProbes.deadline,
                promptSound: Bool = false
            ) {
                self.run = run
                self.items = items
                self.bars = bars
                self.marker = marker
                self.gate = gate
                self.promptWait = promptWait
                self.deadline = deadline
                self.promptSound = promptSound
                started = clock.now
            }

            var timedOut: Bool { clock.now - started > deadline }
        }

        static func pairs(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G11", verdict: .error, reason: "")
            let marker = run.folder.appending(path: switchMarker)
            try? FileManager.default.removeItem(at: marker)
            run.onCleanup { try? FileManager.default.removeItem(at: marker) }
            let bars = currentBars()
            result.measurements["displays"] = bars.map { bar -> [String: Any] in
                [
                    "index": bar.index, "width": bar.width, "builtIn": bar.builtIn,
                    "bar": ProbeValues.rectangle(bar.rect), "onScreen": menuBarShown(bar),
                ]
            }
            guard bars.count == 2 else {
                result.reason = "G11 needs two displays, and \(bars.count) are connected"
                return result
            }
            if let hidden = bars.first(where: { !menuBarShown($0) }) {
                result.reason = "the \(hidden.name)'s menu bar is not on screen"
                return result
            }
            do {
                guard let items = await RoomProbes.makeItems(run, into: &result) else { return result }
                items["I"]?.button?.title = ""
                items["I"]?.button?.image = ReadingProbes.redSquare()
                RoomProbes.apply(shown, to: items)
                let helper = try await run.helper()
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                if !RoomProbes.helperLeftOfAll() {
                    _ = try await helper.send("remove H")
                    _ = try await helper.send("blueitem H")
                    await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                }
                guard RoomProbes.helperLeftOfAll() else {
                    result.reason = "Accessibility did not show the helper's item left of the probe's five items"
                    return result
                }
                let session = Session(run: run, items: items, bars: bars, marker: marker)
                // Held until the run's clean-up pops it, so that an asking window never outlives the run.
                run.onCleanup { session.promptWindow?.close() }
                guard let start = bars.first(where: { onBar($0, session) }) else {
                    result.reason = "the probe's items are not all on one display's menu bar"
                    return result
                }
                result.measurements.merge(await measure(session, start: start)) { _, new in new }
                grade(&result)
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        // MARK: - Phases

        /// Both phases, then the display in use at the start made the one in use again (R1, R3).
        private static func measure(_ session: Session, start: Bar) async -> [String: Any] {
            var phases: [[String: Any]] = []
            var failure: String?
            let order = [start] + session.bars.filter({ $0.index != start.index })
            for bar in order {
                var phase: [String: Any] = ["inUse": bar.index]
                if bar.index != start.index {
                    // Every zone shown: run 3 switched with NookBar's 1080 pt lengths, and macOS put the probe's icon
                    // among other apps' items for the rest of the run (2026-11-20).
                    RoomProbes.apply(shown, to: session.items)
                    try? await Task.sleep(for: .milliseconds(600))
                    let move = await makeInUse(bar, session)
                    phase["switch"] = move.record
                    guard move.moved else {
                        failure = "display switch failed"
                        phases.append(phase)
                        break
                    }
                    // Every item short again, so that all five fit on the bar in use before it is measured.
                    RoomProbes.apply(shown, to: session.items)
                    phase["allOnTarget"] = await waitUntil(.seconds(3)) { onBar(bar, session) }
                }
                let measured = await measurePhase(bar, session)
                phase.merge(measured.record) { _, new in new }
                phases.append(phase)
                if let reason = measured.failure {
                    failure = reason
                    break
                }
            }
            // R7 of SPEC-FURL-2026-11-20-001: the switch back runs with NookBar's own pair collapsed, so that it shows how
            // long the windows read out of order and whether the icon stays in place on both bars.
            var back: [String: Any] = [:]
            if !iconOn(start, session) {
                let collapsed = product(for: session.bars, visibility: .collapsed, alwaysHiddenEmpty: true)
                RoomProbes.apply(collapsed, to: session.items)
                try? await Task.sleep(for: .milliseconds(600))
                back = await makeInUse(start, session, expecting: collapsed).record
                back["lengths"] = collapsed.record
                back["bars"] = await barsAfterSwitch(session)
            }
            RoomProbes.apply(shown, to: session.items)
            try? await Task.sleep(for: .milliseconds(600))
            try? FileManager.default.removeItem(at: session.marker)
            return [
                "startDisplay": start.index, "phases": phases, "failure": failure ?? NSNull(), "backToStart": back,
                "endedOnStartDisplay": iconOn(start, session), "prompts": session.prompts,
                "seconds": seconds(session.clock.now - session.started),
            ]
        }

        /// Whether `condition` holds within `limit`, read every 50 ms.
        static func waitUntil(_ limit: Duration, _ condition: () -> Bool) async -> Bool {
            let clock = ContinuousClock()
            let start = clock.now
            while clock.now - start < limit {
                if condition() { return true }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return condition()
        }

        /// One phase: every zone shown, then the samples (R7 of SPEC-FURL-2026-11-20-001). The shared lengths, the hold
        /// sweep and its halving measured finding 38 and are no longer run.
        private static func measurePhase(_ bar: Bar, _ session: Session) async -> (
            record: [String: Any], failure: String?
        ) {
            // Run 3's second phase was measured on the other display, its icon back there a second after the switch:
            // each sample now checks that `bar`'s display is still the one in use (2026-11-20).
            guard iconOn(bar, session) else { return ([:], "the display in use is not \(bar.name)'s") }
            let all = await sample("all-shown", shown, visibility: .allShown, inUse: bar, session, settleFirst: false)
            session.calibration = all.bars
            var record: [String: Any] = ["calibration": all.record]
            for other in session.bars where all.bars[other.index].map({ $0.red == nil || $0.blue == nil }) ?? true {
                return (record, "\(other.name) uncalibrated")
            }
            var samples: [Sample] = []
            for candidate in candidates(for: session.bars) {
                guard !session.timedOut else {
                    return (record.merging(["samples": samples.map(\.record)]) { $1 }, "timed out")
                }
                guard iconOn(bar, session) else {
                    return (
                        record.merging(["samples": samples.map(\.record)]) { $1 },
                        "the display in use changed during \(bar.name)'s phase"
                    )
                }
                samples.append(
                    await sample(
                        candidate.name, candidate.lengths, visibility: candidate.visibility, inUse: bar, session))
            }
            record["samples"] = samples.map(\.record)
            if !iconOn(bar, session) { return (record, "the display in use changed during \(bar.name)'s phase") }
            return (record, session.timedOut ? "timed out" : nil)
        }

        /// The samples of R7 of SPEC-FURL-2026-11-20-001: NookBar's own pair for the connected displays with Always
        /// hidden empty (C0), holding items (Pb) and with Hidden shown (H), then G11's three uneven Hidden pairs, the
        /// Always hidden pair shown in those (D3). Then R1 of SPEC-FURL-2026-11-22-001: right items the built-in bar
        /// keeps (700 pt or less) with a 1200 pt left item, whose total near 1900 pt drew no « on the LG in runs 2 and 3
        /// (S950, S1000), on Hidden alone and on both pairs (C11b), and the even pair NookBar used under
        /// SPEC-FURL-2026-11-21-009 (E0).
        static func candidates(
            for bars: [Bar]
        ) -> [(name: String, lengths: RoomProbes.Lengths, visibility: ZoneVisibility)] {
            func hidden(right: Double, left: Double) -> RoomProbes.Lengths {
                RoomProbes.Lengths(
                    hiddenDivider: CGFloat(left), hiddenExtension: CGFloat(right), alwaysHiddenDivider: 1,
                    alwaysHiddenExtension: 0)
            }
            func both(right: Double, left: Double) -> RoomProbes.Lengths {
                RoomProbes.Lengths(
                    hiddenDivider: CGFloat(left), hiddenExtension: CGFloat(right), alwaysHiddenDivider: CGFloat(left),
                    alwaysHiddenExtension: CGFloat(right))
            }
            var hiddenShown = ZoneVisibility.collapsed
            hiddenShown.show(.hidden)
            return [
                ("C0", product(for: bars, visibility: .collapsed, alwaysHiddenEmpty: true), .collapsed),
                ("Pb", product(for: bars, visibility: .collapsed, alwaysHiddenEmpty: false), .collapsed),
                ("H", product(for: bars, visibility: hiddenShown, alwaysHiddenEmpty: false), hiddenShown),
                ("C1", hidden(right: 637, left: 1080), .collapsed), ("C2", hidden(right: 1080, left: 637), .collapsed),
                ("C10", hidden(right: 637, left: 1150), .collapsed),
                ("C11", hidden(right: 700, left: 1200), .collapsed), ("C11b", both(right: 700, left: 1200), .collapsed),
                ("C12", hidden(right: 690, left: 1200), .collapsed),
                ("C13", hidden(right: 680, left: 1200), .collapsed),
                ("C14", hidden(right: 650, left: 1200), .collapsed),
                ("E0", hidden(right: 1080, left: 1080), .collapsed),
            ]
        }

        /// NookBar's lengths for `visibility` with `bars` connected, from its own layout code, so that a run after a fix
        /// checks it (D8 of SPEC-FURL-2026-11-20-001): the spanning pair since SPEC-FURL-2026-11-22-002 (D4 there).
        static func product(
            for bars: [Bar], visibility: ZoneVisibility, alwaysHiddenEmpty: Bool
        ) -> RoomProbes.Lengths {
            let states = ZoneLayout.states(
                visibility: visibility, collapsed: CollapsedLength().pair(forWidths: bars.map(\.width)), lines: true,
                alwaysHiddenHasItems: !alwaysHiddenEmpty, alwaysHiddenEmpty: alwaysHiddenEmpty)
            func length(_ control: ControlItem) -> CGFloat { CGFloat(states[control]?.length ?? 0) }
            return RoomProbes.Lengths(
                hiddenDivider: length(.hiddenDivider), hiddenExtension: length(.hiddenExtension),
                alwaysHiddenDivider: length(.alwaysHiddenDivider), alwaysHiddenExtension: length(.alwaysHiddenExtension)
            )
        }

        /// What NookBar's check expects with `lengths` set while a display `width` points wide is in use (R2 of
        /// SPEC-FURL-2026-11-20-001).
        static func expectation(
            _ lengths: RoomProbes.Lengths, inUseWidth width: Double, _ session: Session
        ) -> ControlCheck.Expectation {
            let widest = session.bars.map(\.width).max() ?? width
            return ControlCheck.Expectation(
                lengths: [
                    .hiddenDivider: Double(lengths.hiddenDivider), .hiddenExtension: Double(lengths.hiddenExtension),
                    .alwaysHiddenDivider: Double(lengths.alwaysHiddenDivider),
                    .alwaysHiddenExtension: Double(lengths.alwaysHiddenExtension),
                ], narrowerBar: width.rounded() < widest.rounded())
        }

        /// Each bar's picture after the switch back: whether the blue square is gone and the red one in place.
        static func barsAfterSwitch(_ session: Session) async -> [String: Any] {
            var bars: [String: Any] = [:]
            for bar in session.bars {
                guard let image = try? await SCScreenshotManager.captureImage(in: bar.rect) else { continue }
                let file = "\(session.gate)-switch-display\(bar.index).png"
                try? ReadingProbes.png(image)?.write(to: session.run.folder.appending(path: file))
                let (red, blue) = squares(in: image, width: Double(bar.rect.width))
                bars["display\(bar.index)"] =
                    reading(red: red, blue: blue, against: session.calibration[bar.index]).record
            }
            return bars
        }

        // MARK: - One sample

        /// Every zone shown for 300 ms, the lengths set, 600 ms, then the reads (D3).
        private static func sample(
            _ name: String, _ lengths: RoomProbes.Lengths, visibility: ZoneVisibility, inUse: Bar, _ session: Session,
            settleFirst: Bool = true
        ) async -> Sample {
            if settleFirst {
                RoomProbes.apply(shown, to: session.items)
                try? await Task.sleep(for: .milliseconds(300))
            }
            RoomProbes.apply(lengths, to: session.items)
            try? await Task.sleep(for: .milliseconds(600))
            var sample = Sample(name: name, lengths: lengths)
            sample.frames = controlFrames(session.items)
            sample.report = ControlCheck.check(
                sample.frames, visibility: visibility,
                expecting: expectation(lengths, inUseWidth: inUse.width, session))
            sample.helperListed = ProbeEvents.ownFrames()[ReadingProbes.helperItem] != nil
            sample.chevronOn = ProbeMenuBar.items(ofBundles: [menuBarAgent]).compactMap { reading in
                guard reading.role == "AXButton", let frame = reading.frame, (14...24).contains(frame.width) else {
                    return nil
                }
                return session.bars.first { $0.rect.contains(CGPoint(x: frame.midX, y: frame.midY)) }?.index
            }
            sample.menusEnd = ReadingProbes.appMenusMaxX()
            sample.front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            for bar in session.bars {
                guard let image = try? await SCScreenshotManager.captureImage(in: bar.rect) else { continue }
                let file = "G11-\(inUse.index)-\(name)-display\(bar.index).png"
                try? ReadingProbes.png(image)?.write(to: session.run.folder.appending(path: file))
                let (red, blue) = squares(in: image, width: Double(bar.rect.width))
                sample.bars[bar.index] = reading(red: red, blue: blue, against: session.calibration[bar.index])
            }
            return sample
        }

        /// R2 on one bar: the blue square gone, the red one in place, and whether the pair took no room there: the blue
        /// square back within `droppedMargin` of its gap to the red one with every zone shown.
        static func reading(red: Square?, blue: Square?, against calibration: BarReading?) -> BarReading {
            let redInPlace =
                if let red, let before = calibration?.red {
                    abs(red.span.lowerBound - before.span.lowerBound) <= inPlace
                } else {
                    calibration == nil && red != nil
                }
            var dropped = false
            if let red, let blue, let shownRed = calibration?.red, let shownBlue = calibration?.blue {
                let shownGap = shownRed.span.lowerBound - shownBlue.span.upperBound
                dropped = red.span.lowerBound - blue.span.upperBound <= shownGap + droppedMargin
            }
            return BarReading(red: red, blue: blue, blueGone: blue == nil, redInPlace: redInPlace, dropped: dropped)
        }

        /// AppKit's frames of the windows of the items a gate made, five or with G13's filler six, as NookBar reads its
        /// own items: drawn when not covered, on when visible.
        static func controlFrames(_ items: [String: NSStatusItem]) -> [ControlItem: ControlFrame] {
            var frames: [ControlItem: ControlFrame] = [:]
            for (control, title) in RoomProbes.order {
                guard let item = items[title] else { continue }
                let window = item.button?.window
                let frame = window?.frame ?? .zero
                frames[control] = ControlFrame(
                    frame: ScreenRect(
                        x: Double(frame.minX), y: Double(frame.minY), width: Double(frame.width),
                        height: Double(frame.height)),
                    drawn: window?.occlusionState.contains(.visible) ?? false, visible: item.isVisible)
            }
            return frames
        }

        // MARK: - Pictures

        /// The red and the blue square in a picture of a bar `width` points wide: a block of connected cells of that
        /// colour on a 2-pixel grid, 10 to 22 pt on each side, filling at least 85 % of its box and touching neither the
        /// top nor the bottom of the bar. The first run counted colour alone, and wallpaper seen through the bar and
        /// other apps' icons took the blue square's place (2026-11-20, D1). Red is any strong red, since a bar that is
        /// not the active one draws the icon paler (G7); blue is G1's test.
        static func squares(in image: CGImage, width: Double) -> (red: Square?, blue: Square?) {
            let pixelsWide = image.width
            let pixelsHigh = image.height
            guard pixelsWide > 0, pixelsHigh > 0, width > 0 else { return (nil, nil) }
            var bytes = [UInt8](repeating: 0, count: pixelsWide * pixelsHigh * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                    let context = CGContext(
                        data: buffer.baseAddress, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8,
                        bytesPerRow: pixelsWide * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: pixelsWide, height: pixelsHigh))
                return true
            }
            guard drawn else { return (nil, nil) }
            let columns = (pixelsWide + 1) / 2
            let rows = (pixelsHigh + 1) / 2
            var reds = [Bool](repeating: false, count: columns * rows)
            var blues = [Bool](repeating: false, count: columns * rows)
            for row in 0..<rows {
                for column in 0..<columns {
                    let offset = (row * 2 * pixelsWide + column * 2) * 4
                    let red = Int(bytes[offset])
                    let green = Int(bytes[offset + 1])
                    let blue = Int(bytes[offset + 2])
                    reds[row * columns + column] = red > 120 && red - max(green, blue) > 50
                    blues[row * columns + column] = blue > 178 && red < 90 && green < 90
                }
            }
            let grid = Grid(columns: columns, rows: rows, pointsPerCell: 2 * width / Double(pixelsWide))
            return (largest(blocks(reds, grid)), largest(blocks(blues, grid)))
        }

        /// The 2-pixel grid a picture is read on.
        private struct Grid {
            let columns: Int
            let rows: Int
            let pointsPerCell: Double
        }

        /// Every square block of `mask`'s connected cells (D1).
        private static func blocks(_ mask: [Bool], _ grid: Grid) -> [Square] {
            var seen = [Bool](repeating: false, count: mask.count)
            var found: [Square] = []
            for start in mask.indices where mask[start] && !seen[start] {
                var stack = [start]
                seen[start] = true
                var left = grid.columns
                var right = 0
                var top = grid.rows
                var bottom = 0
                var cells = 0
                while let cell = stack.popLast() {
                    let column = cell % grid.columns
                    let row = cell / grid.columns
                    cells += 1
                    left = min(left, column)
                    right = max(right, column)
                    top = min(top, row)
                    bottom = max(bottom, row)
                    var neighbours: [Int] = []
                    if column > 0 { neighbours.append(cell - 1) }
                    if column < grid.columns - 1 { neighbours.append(cell + 1) }
                    if row > 0 { neighbours.append(cell - grid.columns) }
                    if row < grid.rows - 1 { neighbours.append(cell + grid.columns) }
                    for neighbour in neighbours where mask[neighbour] && !seen[neighbour] {
                        seen[neighbour] = true
                        stack.append(neighbour)
                    }
                }
                let wide = right - left + 1
                let high = bottom - top + 1
                let fill = Double(cells) / Double(wide * high)
                let sides = [Double(wide), Double(high)].map { $0 * grid.pointsPerCell }
                guard sides.allSatisfy({ (10...22).contains($0) }), fill >= 0.85, top > 0, bottom < grid.rows - 1
                else { continue }
                found.append(
                    Square(
                        span: (Double(left) * grid.pointsPerCell)...(Double(right + 1) * grid.pointsPerCell),
                        matches: cells, fill: fill))
            }
            return found
        }

        /// The block with the most cells, with how many others there were.
        private static func largest(_ found: [Square]) -> Square? {
            guard var best = found.max(by: { $0.matches < $1.matches }) else { return nil }
            best.others = found.count - 1
            return best
        }

        // MARK: - Displays

        /// Each display's menu bar, in `NSScreen.screens` order.
        static func currentBars() -> [Bar] {
            zip(NSScreen.screens, ProbeGuard.menuBars).enumerated().map { index, pair in
                Bar(index: index, rect: pair.1, screen: pair.0)
            }
        }

        /// Whether the Window Server shows `bar`'s menu bar: a window at the main menu level on screen at the bar's top
        /// left, as full screen moves it above the display (R1.c).
        static func menuBarShown(_ bar: Bar) -> Bool {
            guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
            else { return false }
            let level = Int(CGWindowLevelForKey(.mainMenuWindow))
            return windows.contains { window in
                guard window[kCGWindowLayer as String] as? Int == level,
                    let bounds = window[kCGWindowBounds as String] as? [String: Double]
                else { return false }
                return abs((bounds["X"] ?? -1) - Double(bar.rect.minX)) < 1
                    && abs((bounds["Y"] ?? -1) - Double(bar.rect.minY)) < 1
            }
        }

        static func screenNumber(_ window: NSWindow?) -> UInt32? {
            (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        }

        /// Whether the icon's window is on `bar`'s display and Accessibility puts the icon on that menu bar: NookBar
        /// follows its icon's window too (`iconDisplay`), and items too long for a bar never land on it (2026-11-20).
        static func iconOn(_ bar: Bar, _ session: Session) -> Bool {
            guard screenNumber(session.items["I"]?.button?.window) == bar.number,
                let icon = ProbeEvents.ownFrames()[RoomProbes.identifier("I")]
            else { return false }
            return bar.rect.contains(CGPoint(x: icon.midX, y: icon.midY))
        }

        /// Whether the windows of the items the gate made are on `bar`'s display and Accessibility puts the icon on its
        /// menu bar.
        static func onBar(_ bar: Bar, _ session: Session) -> Bool {
            let windows = session.items.values.map { $0.button?.window }
            guard windows.allSatisfy({ screenNumber($0) == bar.number }),
                let icon = ProbeEvents.ownFrames()[RoomProbes.identifier("I")]
            else { return false }
            return bar.rect.contains(CGPoint(x: icon.midX, y: icon.midY))
        }

        // MARK: - The display in use

        /// Makes `bar`'s display the one in use with one click of the owner's on that display, until the icon is on its
        /// bar three reads in a row (D2). The first run found that the probe's own key panel, and its own window
        /// with the probe made active, move nothing: the probe has no menu bar of its own (2026-11-20).
        static func makeInUse(
            _ bar: Bar, _ session: Session, expecting lengths: RoomProbes.Lengths? = nil
        ) async -> (record: [String: Any], moved: Bool) {
            guard session.prompts < maximumPrompts else { return (["prompts": "used up"], false) }
            session.prompts += 1
            let line = "\(session.prompts) display \(bar.index + 1) (\(Int(bar.width)) pt)\n"
            try? line.write(to: session.marker, atomically: true, encoding: .utf8)
            defer {
                try? FileManager.default.removeItem(at: session.marker)
                session.promptWindow?.close()
                session.promptWindow = nil
            }
            // The owner may not watch the terminal: the ask shows on that display too.
            session.promptWindow?.close()
            session.promptWindow = askingWindow(on: bar.screen, gate: session.gate)
            // The owner may look away while a phase runs: a sound says that the click is wanted now (run 2 of G13 on
            // 2026-11-24 lost its second phase to a prompt nobody saw).
            if session.promptSound { NSSound(named: NSSound.Name("Glass"))?.play() }
            let move = await waitForMove(to: bar, session, limit: session.promptWait, expecting: lengths)
            return (move.record.merging(["trigger": "owner-click"]) { $1 }, move.moved)
        }

        /// A window in the middle of `screen` that asks the owner for one click on that display's desktop or another
        /// app's window. Clicks go through it, so that the click lands on what is below and makes that display the one in
        /// use; the probe posts nothing (INV1, D2).
        private static func askingWindow(on screen: NSScreen, gate: String) -> NSWindow {
            let visible = screen.visibleFrame
            let frame = NSRect(x: visible.midX - 260, y: visible.midY - 55, width: 520, height: 110)
            let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "NookBar probe \(gate)"
            window.level = .floating
            window.ignoresMouseEvents = true
            let label = NSTextField(
                wrappingLabelWithString:
                    "Click once on this display's desktop, then rest the pointer on this display's menu bar without "
                    + "clicking until this window closes. Then keep your hands off.")
            label.alignment = .center
            label.frame = NSRect(x: 16, y: 12, width: 488, height: 64)
            window.contentView?.addSubview(label)
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
            return window
        }

        /// Reads the five windows every 20 ms until the icon is on `bar` three reads in a row, then 1 s more, keeping
        /// how long each run of reads out of order lasted (D2); `moved` is false when the icon never is within `limit`.
        private static func waitForMove(
            to bar: Bar, _ session: Session, limit: Duration, expecting lengths: RoomProbes.Lengths? = nil
        ) async -> (
            record: [String: Any], moved: Bool
        ) {
            let clock = ContinuousClock()
            let start = clock.now
            var firstMove: Duration?
            var settled: Duration?
            var inARow = 0
            var outSince: ContinuousClock.Instant?
            var longestOut = Duration.zero
            var reads = 0
            var outOfOrderReads = 0
            while clock.now - start < limit + (settled == nil ? .zero : .seconds(1)) {
                reads += 1
                let windowsWidth = (session.items["I"]?.button?.window?.screen?.frame.width).map(Double.init)
                let placement = ControlCheck.check(
                    controlFrames(session.items), visibility: .collapsed,
                    expecting: lengths.flatMap { lengths in
                        windowsWidth.map { expectation(lengths, inUseWidth: $0, session) }
                    }
                ).placement
                if placement == .outOfOrder {
                    outOfOrderReads += 1
                    outSince = outSince ?? clock.now
                } else if let since = outSince {
                    longestOut = max(longestOut, clock.now - since)
                    outSince = nil
                }
                if firstMove == nil, screenNumber(session.items["I"]?.button?.window) == bar.number {
                    firstMove = clock.now - start
                }
                if settled == nil {
                    inARow = iconOn(bar, session) ? inARow + 1 : 0
                    if inARow >= 3 { settled = clock.now - start }
                } else if let settled, clock.now - start >= settled + .seconds(1) {
                    break
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            if let since = outSince { longestOut = max(longestOut, clock.now - since) }
            // What the probe last saw, so that a switch that failed says why (run 2 of 2026-11-20 recorded nothing).
            let icon = ProbeEvents.ownFrames()[RoomProbes.identifier("I")]
            return (
                [
                    "settled": settled != nil,
                    "firstMoveMilliseconds": firstMove.map { seconds($0) * 1000 } ?? NSNull(),
                    "settledMilliseconds": settled.map { seconds($0) * 1000 } ?? NSNull(), "reads": reads,
                    "outOfOrderReads": outOfOrderReads, "longestOutOfOrderMilliseconds": seconds(longestOut) * 1000,
                    "iconWindowScreen": screenNumber(session.items["I"]?.button?.window).map { Int($0) } ?? NSNull(),
                    "targetScreen": bar.number.map { Int($0) } ?? NSNull(),
                    "iconAccessibility": icon.map { ProbeValues.rectangle($0) } ?? NSNull(),
                    "windowsOnTarget": RoomProbes.order.filter {
                        screenNumber(session.items[$0.title]?.button?.window) == bar.number
                    }.map(\.title),
                ], settled != nil
            )
        }

        static func seconds(_ duration: Duration) -> Double {
            Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        }

        // MARK: - The verdict

        /// R7 of SPEC-FURL-2026-11-20-001: a sample passes when, in both phases, both bars lose the blue square and keep
        /// the red one in place, and NookBar's check reads the bar in use in order with nothing dropped. The verdict is
        /// NookBar's own pair: C0, Pb and H passing, and the switch back with that pair collapsed leaving the red square
        /// in place on both bars.
        private static func grade(_ result: inout ProbeResult) {
            if let failure = result.measurements["failure"] as? String {
                result.verdict = .error
                result.reason = failure
                return
            }
            let phases = result.measurements["phases"] as? [[String: Any]] ?? []
            var outcomes: [String: [(hides: Bool, redStays: Bool, clean: Bool)]] = [:]
            var order: [String] = []
            for phase in phases {
                for sample in phase["samples"] as? [[String: Any]] ?? [] {
                    guard let name = sample["name"] as? String else { continue }
                    let bars = (sample["bars"] as? [String: [String: Any]] ?? [:]).values
                    let hides = bars.count == 2 && bars.allSatisfy { $0["blueGone"] as? Bool == true }
                    let redStays = bars.count == 2 && bars.allSatisfy { $0["redInPlace"] as? Bool == true }
                    if outcomes[name] == nil { order.append(name) }
                    outcomes[name, default: []].append(
                        (hides, redStays, sample["controllerClean"] as? Bool == true))
                }
            }
            let complete = order.filter { outcomes[$0]?.count == phases.count && phases.count == 2 }
            let passing = complete.filter { outcomes[$0]?.allSatisfy { $0.hides && $0.redStays && $0.clean } == true }
            let hiding = complete.filter { outcomes[$0]?.allSatisfy(\.hides) == true }
            result.measurements["candidates"] = complete.map { name -> [String: Any] in
                let phaseOutcomes = outcomes[name] ?? []
                return [
                    "name": name, "passes": passing.contains(name), "hidesOnBothBars": hiding.contains(name),
                    "phases": phaseOutcomes.map { ["hides": $0.hides, "redStays": $0.redStays, "clean": $0.clean] },
                ]
            }
            let product = ["C0", "Pb", "H"]
            // The switch back counts only when the windows moved: with no click, nothing moved and the icon stays put.
            let backToStart = result.measurements["backToStart"] as? [String: Any]
            let back = backToStart?["settled"] as? Bool == true ? backToStart?["bars"] as? [String: [String: Any]] : nil
            let switchKeepsIcon = back.map { bars in
                bars.count == 2 && bars.values.allSatisfy { $0["redInPlace"] as? Bool == true }
            }
            result.measurements["switchKeepsIcon"] = switchKeepsIcon ?? NSNull()
            let others = "; passing: " + (passing.isEmpty ? "none" : passing.joined(separator: ", "))
            if product.allSatisfy(passing.contains), switchKeepsIcon != false {
                result.verdict = .yes
                result.reason =
                    "NookBar's pair hides the items on both bars with either display in use"
                    + (switchKeepsIcon == nil ? ", no switch back measured" : "") + others
            } else if product.allSatisfy(hiding.contains) {
                result.verdict = .partial
                result.reason =
                    "NookBar's pair hides the items on both bars, but "
                    + (switchKeepsIcon == false ? "the switch back moved the icon" : "moves the icon or reads wrong")
                    + others
            } else {
                result.verdict = .no
                result.reason =
                    "NookBar's pair leaves items in view: "
                    + product.filter { !hiding.contains($0) }.joined(separator: ", ") + others
            }
        }
    }
#endif
