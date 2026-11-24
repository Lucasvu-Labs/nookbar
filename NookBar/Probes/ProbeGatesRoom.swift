#if DEBUG
    import AppKit
    import NookBarCore
    import ScreenCaptureKit

    /// G10 (SPEC-FURL-2026-11-09-002): where macOS puts NookBar's five items, which the probe makes again in NookBar's
    /// creation order, and the helper's blue item on their left: in each zone state, held; while both pairs grow along
    /// NookBar's spring; and at a length that just fills the room left of the Hidden extension. It measures the app in
    /// front, then each app the owner brings to the front within 45 s. It posts no event and activates no app (R3): only
    /// the lengths of the probe's own items change. NookBar has had a sixth item, the Hidden zone's filler, since
    /// SPEC-FURL-2026-11-24-004: G10, G11 and G12 make the five they measured, and G13 measures the filler.
    enum RoomProbes {
        /// The file `scripts/probes.sh` waits for before it asks the owner to bring other apps to the front (D4).
        static let watchingMarker = "G10-watching"
        static let watchSeconds = 45.0
        /// How many apps besides the first one G10 measures.
        static let otherApps = 3
        /// NookBar's collapsed length on a 2560 pt display: 90 % of G1's 1200 pt.
        static let workingLength: CGFloat = 1080
        /// What the just-fits state leaves between the app menus and the Hidden divider's window (Q2).
        static let margin: CGFloat = 8
        /// The width AppKit adds around a status item's length in its window (finding 18).
        static let windowPadding: CGFloat = 16

        /// The probe's stand-ins for NookBar's items, in `ControlItem.creationOrder`, with the title each carries: the
        /// six G13 makes.
        static let order: [(control: ControlItem, title: String)] = ControlItem.creationOrder.map { control in
            switch control {
            case .icon: (control, "I")
            case .hiddenExtension: (control, "HE")
            case .hiddenFiller: (control, "F")
            case .hiddenDivider: (control, "HD")
            case .alwaysHiddenExtension: (control, "AE")
            case .alwaysHiddenDivider: (control, "AD")
            }
        }

        /// The five G10, G11 and G12 make, in the same order: NookBar's items without the Hidden zone's filler, as
        /// those gates measured them.
        static let pairOrder = order.filter { !$0.control.isFiller }

        static func identifier(_ title: String) -> String { "nookbar.probe." + title }

        /// The lengths of the four items of the two pairs.
        struct Lengths {
            var hiddenDivider: CGFloat
            var hiddenExtension: CGFloat
            var alwaysHiddenDivider: CGFloat
            var alwaysHiddenExtension: CGFloat
            /// The Hidden zone's filler, between its divider and its extension, which only G13 makes.
            var filler: CGFloat = 0

            /// Every zone shown, as slice 4 sets it: dividers 1 pt, extensions 0 pt.
            static let shown = Lengths(
                hiddenDivider: 1, hiddenExtension: 0, alwaysHiddenDivider: 1, alwaysHiddenExtension: 0)

            static func hiddenShown(_ length: CGFloat) -> Lengths {
                Lengths(
                    hiddenDivider: 1, hiddenExtension: 0, alwaysHiddenDivider: length, alwaysHiddenExtension: length)
            }

            static func collapsed(_ length: CGFloat) -> Lengths {
                Lengths(
                    hiddenDivider: length, hiddenExtension: length, alwaysHiddenDivider: length,
                    alwaysHiddenExtension: length)
            }

            var record: [String: Double] {
                [
                    "HD": Double(hiddenDivider), "HE": Double(hiddenExtension), "AD": Double(alwaysHiddenDivider),
                    "AE": Double(alwaysHiddenExtension),
                ]
            }
        }

        static func layout(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G10", verdict: .error, reason: "")
            let marker = run.folder.appending(path: watchingMarker)
            try? FileManager.default.removeItem(at: marker)
            run.onCleanup { try? FileManager.default.removeItem(at: marker) }
            do {
                guard let items = await makeItems(run, into: &result) else { return result }
                let helper = try await run.helper()
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                if !helperLeftOfAll() {
                    // A new item that went to the right of the probe's items is made again, as G1 does.
                    _ = try await helper.send("remove H")
                    _ = try await helper.send("blueitem H")
                    await ProbeEvents.waitForOwnItems([ReadingProbes.helperItem])
                    result.measurements["helperMadeAgain"] = true
                }
                guard helperLeftOfAll() else {
                    result.reason = "Accessibility did not show the helper's item left of the probe's five items"
                    result.measurements["framesFound"] = ProbeEvents.ownFrames().keys.sorted()
                    return result
                }
                guard let first = front() else {
                    result.reason = "no app is in front"
                    return result
                }
                var apps: [[String: Any]] = [await measure(app: first, index: 0, items: items, folder: run.folder)]
                try? Data().write(to: marker)
                var seen: Set<String> = [first, ProbeMenuBar.nookBarID]
                let deadline = Date().addingTimeInterval(watchSeconds)
                while Date() < deadline, apps.count <= otherApps {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard let bundle = front(), !seen.contains(bundle) else { continue }
                    try? await Task.sleep(for: .seconds(1))
                    guard front() == bundle else { continue }
                    seen.insert(bundle)
                    apps.append(await measure(app: bundle, index: apps.count, items: items, folder: run.folder))
                }
                try? FileManager.default.removeItem(at: marker)
                result.measurements = [
                    "apps": apps,
                    "menuBarWidths": ProbeGuard.menuBars.map { Double($0.width) },
                    "workingLength": Double(workingLength),
                    "margin": Double(margin),
                    "windowPadding": Double(windowPadding),
                    "creationOrder": pairOrder.map(\.title),
                    "madeAgain": result.measurements["madeAgain"] ?? [String](),
                    "helperMadeAgain": result.measurements["helperMadeAgain"] ?? false,
                ]
                let whole = apps.filter { $0["interrupted"] as? Bool == false && $0["unreadable"] as? Bool != true }
                let passing = whole.filter { $0["passes"] as? Bool == true }
                // R1's first just-fits formula, without the window padding, graded beside it for the owner (F12).
                let passingPlain = whole.filter { $0["passesPlain"] as? Bool == true }
                result.measurements["verdictPlain"] =
                    whole.isEmpty
                    ? "error" : passingPlain.count == whole.count ? "yes" : passingPlain.isEmpty ? "no" : "partial"
                if whole.isEmpty {
                    result.reason = "no app measured whole"
                } else if passing.count == whole.count {
                    result.verdict = .yes
                    result.reason =
                        "the just-fits state hid the item on the left with the icon in place in all \(whole.count) apps measured whole"
                } else if passing.isEmpty {
                    result.verdict = .no
                    result.reason = "the just-fits state passed in none of the \(whole.count) apps measured whole"
                } else {
                    result.verdict = .partial
                    result.reason =
                        "the just-fits state passed in \(passing.count) of the \(whole.count) apps measured whole"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// The items titled `titles`, right to left, each left of the one before, made again once if it is not (as G1
        /// does): the five of `pairOrder` unless a gate names its own, as G13 does with the six of `order`. The icon
        /// takes its own length, a divider 1 pt and every other item 0 pt.
        static func makeItems(
            _ run: ProbeRun, into result: inout ProbeResult, titles: [String] = pairOrder.map(\.title)
        ) async -> [String: NSStatusItem]? {
            var items: [String: NSStatusItem] = [:]
            var madeAgain: [String] = []
            var previous: String?
            for title in titles {
                let length: CGFloat =
                    switch title {
                    case "I": NSStatusItem.variableLength
                    case "HD", "AD": 1
                    default: 0
                    }
                var item = run.statusItem(title: title, length: length)
                await ProbeEvents.waitForOwnItems([identifier(title)])
                if let previous, !isLeft(title, of: previous) {
                    run.remove(item)
                    item = run.statusItem(title: title, length: length)
                    await ProbeEvents.waitForOwnItems([identifier(title)])
                    madeAgain.append(title)
                    guard isLeft(title, of: previous) else {
                        result.reason = "the probe's item \(title) did not land left of \(previous)"
                        result.measurements["framesFound"] = ProbeEvents.ownFrames().keys.sorted()
                        return nil
                    }
                }
                items[title] = item
                previous = title
            }
            result.measurements["madeAgain"] = madeAgain
            return items
        }

        static func isLeft(_ title: String, of other: String) -> Bool {
            let frames = ProbeEvents.ownFrames()
            guard let left = frames[identifier(title)], let right = frames[identifier(other)] else { return false }
            return left.minX < right.minX
        }

        /// Whether Accessibility puts the helper's item left of every item titled `titles`: the ones a gate made.
        static func helperLeftOfAll(_ titles: [String] = pairOrder.map(\.title)) -> Bool {
            let frames = ProbeEvents.ownFrames()
            guard let helper = frames[ReadingProbes.helperItem] else { return false }
            return titles.allSatisfy { frames[identifier($0)].map { helper.minX < $0.minX } ?? false }
        }

        private static func front() -> String? {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }

        static func apply(_ lengths: Lengths, to items: [String: NSStatusItem]) {
            items["HD"]?.length = lengths.hiddenDivider
            items["HE"]?.length = lengths.hiddenExtension
            items["AD"]?.length = lengths.alwaysHiddenDivider
            items["AE"]?.length = lengths.alwaysHiddenExtension
            items["F"]?.length = lengths.filler
        }

        /// One app: the held states, the just-fits state and the spring, stopping as `interrupted` when another app
        /// comes to the front (R1.c).
        private static func measure(
            app bundle: String, index: Int, items: [String: NSStatusItem], folder: URL
        ) async -> [String: Any] {
            var record: [String: Any] = ["bundle": bundle, "interrupted": false]
            var samples: [[String: Any]] = []
            let held: [(String, Lengths)] = [
                ("all-shown", .shown), ("hidden-shown-1080", .hiddenShown(1080)), ("collapsed-1080", .collapsed(1080)),
                ("hidden-shown-1200", .hiddenShown(1200)), ("collapsed-1200", .collapsed(1200)),
            ]
            var interrupted = false
            for (name, lengths) in held {
                let sample = await sample(name, lengths, items: items, picture: "G10-\(index)-\(name).png", in: folder)
                guard front() == bundle else {
                    interrupted = true
                    break
                }
                samples.append(sample)
            }
            if !interrupted {
                samples.append(contentsOf: await justFits(items: items, index: index, in: folder))
                interrupted = front() != bundle
            }
            if !interrupted {
                record["spring"] = await spring(items: items)
                interrupted = front() != bundle
            }
            apply(.shown, to: items)
            record["interrupted"] = interrupted
            record["samples"] = samples
            // An all-shown state without the icon's frame or the blue item means Accessibility read nothing useful:
            // the app does not count as measured whole (R2's `error`).
            if let shown = samples.first(where: { $0["state"] as? String == "all-shown" }) {
                let frames = shown["accessibilityFrames"] as? [String: Any]
                record["unreadable"] = !(frames?["I"] is [Double]) || shown["helperListed"] as? Bool != true
            }
            let fits = Self.passes(samples, state: "just-fits")
            record["passes"] = fits.0
            record["why"] = fits.1
            let plain = Self.passes(samples, state: "just-fits-plain")
            record["passesPlain"] = plain.0
            record["whyPlain"] = plain.1
            return record
        }

        /// A held state: the lengths set, 600 ms, then the frames, what AppKit draws, and whether the main display's
        /// menu bar picture shows the blue square anywhere (D3).
        private static func sample(
            _ name: String, _ lengths: Lengths, items: [String: NSStatusItem], picture: String, in folder: URL
        ) async -> [String: Any] {
            apply(lengths, to: items)
            try? await Task.sleep(for: .milliseconds(600))
            let frames = ProbeEvents.ownFrames()
            var accessibility: [String: Any] = [:]
            var windows: [String: Any] = [:]
            var drawn: [String: Bool] = [:]
            for (_, title) in pairOrder {
                accessibility[title] = frames[identifier(title)].map(ProbeValues.rectangle) ?? NSNull()
                let window = items[title]?.button?.window
                windows[title] = window.map { [Double($0.frame.minX), Double($0.frame.width)] } ?? NSNull()
                drawn[title] = window?.occlusionState.contains(.visible) ?? false
            }
            accessibility["H"] = frames[ReadingProbes.helperItem].map(ProbeValues.rectangle) ?? NSNull()
            // Other apps' items in view, by bundle, role and frame only, never their titles (S0 R5): MenuBarAgent's
            // items may not behave as the helper's does. Read only in the states the redesign needs, since each read
            // asks every running app.
            let readsOthers = ["all-shown", "collapsed-1080", "just-fits"].contains(name)
            let others = (readsOthers ? ProbeMenuBar.items() : []).compactMap { reading -> [String: Any]? in
                guard let frame = reading.frame else { return nil }
                return [
                    "bundle": reading.bundleID, "role": reading.role ?? NSNull(),
                    "subrole": reading.subrole ?? NSNull(),
                    "frame": ProbeValues.rectangle(frame),
                ]
            }
            return [
                "state": name,
                "lengths": lengths.record,
                "accessibilityFrames": accessibility,
                "windows": windows,
                "drawn": drawn,
                "helperListed": frames[ReadingProbes.helperItem] != nil,
                "helperInPicture": await helperInMainBar(savingAs: picture, in: folder) ?? NSNull(),
                "appMenusMaxX": ReadingProbes.appMenusMaxX() ?? NSNull(),
                "front": front() ?? NSNull(),
                "otherItems": readsOthers ? others : NSNull(),
            ]
        }

        /// Whether the main display's menu bar picture shows the helper's blue square anywhere; nil without a picture.
        private static func helperInMainBar(savingAs name: String, in folder: URL) async -> Bool? {
            guard let bar = ProbeGuard.menuBars.first, let image = try? await SCScreenshotManager.captureImage(in: bar)
            else { return nil }
            try? ReadingProbes.png(image)?.write(to: folder.appending(path: name))
            return ReadingProbes.showsSquare(image, blue: true)
        }

        /// The Hidden extension at the working length and the Hidden divider filling the room between its window and
        /// the app menus, less the margin and the divider's own window padding; the Always Hidden pair stays shown
        /// (R1). `just-fits-plain` leaves out the padding, as R1 first had it.
        private static func justFits(items: [String: NSStatusItem], index: Int, in folder: URL) async -> [[String: Any]]
        {
            let base = Lengths(
                hiddenDivider: 1, hiddenExtension: workingLength, alwaysHiddenDivider: 1, alwaysHiddenExtension: 0)
            apply(base, to: items)
            try? await Task.sleep(for: .milliseconds(600))
            guard let window = items["HE"]?.button?.window, window.occlusionState.contains(.visible),
                let menus = ReadingProbes.appMenusMaxX()
            else {
                return [
                    [
                        "state": "just-fits",
                        "skipped": "the Hidden extension at 1080 pt is not drawn, or the app menus' edge is unknown",
                    ]
                ]
            }
            let room = Double(window.frame.minX) - menus
            var samples: [[String: Any]] = []
            for (name, length) in [
                ("just-fits", room - Double(windowPadding + margin)), ("just-fits-plain", room - Double(margin)),
            ] {
                guard length >= 1 else {
                    samples.append([
                        "state": name, "skipped": "the room left of the Hidden extension is \(room) pt", "room": room,
                    ])
                    continue
                }
                var lengths = base
                lengths.hiddenDivider = CGFloat(length)
                var sample = await sample(name, lengths, items: items, picture: "G10-\(index)-\(name).png", in: folder)
                sample["room"] = room
                samples.append(sample)
            }
            return samples
        }

        /// Both pairs from shown to collapsed at the working length along NookBar's spring: ten lengths 22 ms apart,
        /// each with the time it was set and the frames of the blue item and the icon when they could be read (R1).
        private static func spring(items: [String: NSStatusItem]) async -> [[String: Any]] {
            apply(.shown, to: items)
            try? await Task.sleep(for: .milliseconds(600))
            var samples: [[String: Any]] = []
            let clock = ContinuousClock()
            let start = clock.now
            for step in 1...10 {
                let seconds = SpringCurve.dividerDuration * Double(step) / 10
                let length = workingLength * CGFloat(SpringCurve.dividers.progress(at: seconds))
                apply(
                    Lengths(
                        hiddenDivider: max(1, length), hiddenExtension: max(0, length),
                        alwaysHiddenDivider: max(1, length),
                        alwaysHiddenExtension: max(0, length)), to: items)
                let frames = ProbeEvents.ownFrames()
                let elapsed = clock.now - start
                samples.append([
                    "step": step,
                    "plannedMilliseconds": seconds * 1000,
                    "milliseconds": Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds)
                        * 1000,
                    "length": Double(length),
                    "helperMinX": frames[ReadingProbes.helperItem].map { Double($0.minX) } ?? NSNull(),
                    "iconMinX": frames[identifier("I")].map { Double($0.minX) } ?? NSNull(),
                ])
                let next = start + .milliseconds(Int(SpringCurve.dividerDuration * 1000 * Double(step + 1) / 10))
                if clock.now < next { try? await Task.sleep(until: next, clock: clock) }
            }
            return samples
        }

        /// Whether one app passes R2 in its just-fits state (or `just-fits-plain`), and why not when it does not.
        private static func passes(_ samples: [[String: Any]], state: String) -> (Bool, String) {
            guard let fits = samples.first(where: { $0["state"] as? String == state }) else {
                return (false, "no \(state) state")
            }
            if let skipped = fits["skipped"] as? String { return (false, "\(state) skipped: " + skipped) }
            guard let shown = samples.first(where: { $0["state"] as? String == "all-shown" }) else {
                return (false, "no all-shown state")
            }
            func iconX(_ sample: [String: Any]) -> Double? {
                ((sample["accessibilityFrames"] as? [String: Any])?["I"] as? [Double])?.first
            }
            func window(_ sample: [String: Any], _ title: String) -> [Double]? {
                (sample["windows"] as? [String: Any])?[title] as? [Double]
            }
            var problems: [String] = []
            if fits["helperInPicture"] as? Bool != false { problems.append("the blue item shows in the picture") }
            if fits["helperListed"] as? Bool != false { problems.append("Accessibility still lists the blue item") }
            if (fits["drawn"] as? [String: Bool])?["I"] != true { problems.append("the icon is not drawn") }
            if let now = iconX(fits), let before = iconX(shown) {
                if abs(now - before) > 1 { problems.append("the icon moved \(now - before) pt") }
            } else {
                problems.append("the icon has no frame")
            }
            if let extensionWindow = window(fits, "HE"), let iconWindow = window(fits, "I"),
                extensionWindow.count == 2, iconWindow.count == 2
            {
                let gap = iconWindow[0] - (extensionWindow[0] + extensionWindow[1])
                if abs(gap) > 2 { problems.append("the Hidden extension is \(gap) pt from the icon") }
            } else {
                problems.append("no window for the Hidden extension or the icon")
            }
            return problems.isEmpty ? (true, "passes") : (false, problems.joined(separator: "; "))
        }
    }
#endif
