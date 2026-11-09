#if DEBUG
    import AppKit
    import OSLog
    import ScreenCaptureKit

    /// The gates that post no event: G1 (divider length), G3 (accessibility extras menu bar) and G7 (capture).
    enum ReadingProbes {
        static let helperItem = "nookbar.probe.helper.H"

        /// G1 (D2): how far a divider can push the item on its left. AppKit reads back any length and only logs
        /// "maximum is N" above its limit, and macOS 27 may drop a divider that no longer fits, so the probe sweeps the
        /// length, measures how far the helper's item really moved, and looks at a picture of the menu bar to see
        /// whether that item is still drawn.
        static func dividerLength(_ run: ProbeRun) async -> ProbeResult {
            let started = Date()
            var result = ProbeResult(name: "G1", verdict: .error, reason: "")
            do {
                let helper = try await run.helper()
                var divider = run.statusItem(title: "D", length: 1)
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([helperItem, "nookbar.probe.D"])
                var frames = ProbeEvents.ownFrames()
                if let item = frames[helperItem], let line = frames["nookbar.probe.D"], item.minX > line.minX {
                    // A new item went to the right of the older one, so the divider is made again after it.
                    run.remove(divider)
                    divider = run.statusItem(title: "D", length: 1)
                    await ProbeEvents.waitForOwnItems([helperItem, "nookbar.probe.D"])
                    frames = ProbeEvents.ownFrames()
                    result.measurements["dividerMadeAgain"] = true
                }
                guard let start = frames[helperItem], let line = frames["nookbar.probe.D"], start.minX < line.minX
                else {
                    result.reason = "Accessibility did not show the helper's item left of the divider"
                    result.measurements["framesFound"] = Array(frames.keys).sorted()
                    return result
                }

                var samples: [[String: Any]] = []
                var longestEffective = 0.0
                var hiddenAt: Double?
                func sample(_ length: CGFloat, picture: String? = nil) async -> Bool {
                    divider.length = length
                    try? await Task.sleep(for: .milliseconds(450))
                    let frame = ProbeEvents.ownFrames()[helperItem]
                    let moved = frame.map { Double(start.minX - $0.minX) }
                    let effective = moved.map { abs($0 - Double(length - 1)) <= 6 } ?? false
                    let drawn = await isDrawn(frame, blue: true, savingAs: picture, in: run.folder)
                    let covered = coveringWindows(frame)
                    samples.append([
                        "length": Double(length), "helperMinX": frame.map { Double($0.minX) } ?? NSNull(),
                        "moved": moved ?? NSNull(), "dividerEffective": effective, "helperDrawn": drawn ?? NSNull(),
                        "coveredBy": covered,
                    ])
                    if effective && drawn == false && covered.isEmpty && hiddenAt == nil { hiddenAt = Double(length) }
                    return effective
                }
                for step in 1...26 {
                    let length = CGFloat(step * 100)
                    if await sample(length, picture: step % 5 == 0 ? "G1-length\(Int(length)).png" : nil) {
                        longestEffective = Double(length)
                    }
                }
                // The longest working length, to 1 pt, between the last length that worked and the next step.
                var low = CGFloat(longestEffective)
                var high = low + 100
                while longestEffective > 0 && high - low > 1 {
                    let middle = ((low + high) / 2).rounded(.down)
                    if await sample(middle) { low = middle } else { high = middle }
                }
                let threshold = Double(low)
                // Above AppKit's own maximum: what `length` reads back, and the "maximum is" line AppKit logs.
                divider.length = 10_001
                try? await Task.sleep(for: .milliseconds(450))
                let readBackAbove = Double(divider.length)
                let droppedAbove = ProbeEvents.ownFrames()[helperItem].map { abs($0.minX - start.minX) <= 6 } ?? false
                divider.length = 1

                // Two dividers in a row, each just under the threshold: macOS may limit each item, not the sum.
                divider.length = 1
                _ = try await helper.send("remove H")
                let second = run.statusItem(title: "E", length: 1)
                _ = try await helper.send("blueitem H")
                await ProbeEvents.waitForOwnItems([helperItem, "nookbar.probe.E", "nookbar.probe.D"])
                var both: [String: Any] = ["each": threshold]
                let order = ProbeEvents.ownFrames()
                both["framesBefore"] = [helperItem, "nookbar.probe.E", "nookbar.probe.D"].map { key in
                    order[key].map { [Double($0.minX), Double($0.width)] } ?? []
                }
                if let item = order[helperItem], let near = order["nookbar.probe.E"],
                    let far = order["nookbar.probe.D"],
                    item.minX < near.minX, item.minX < far.minX, threshold > 0
                {
                    divider.length = CGFloat(threshold)
                    second.length = CGFloat(threshold)
                    try? await Task.sleep(for: .milliseconds(600))
                    let frame = ProbeEvents.ownFrames()[helperItem]
                    let moved = frame.map { Double(item.minX - $0.minX) }
                    both["moved"] = moved ?? NSNull()
                    both["bothEffective"] = moved.map { abs($0 - 2 * (threshold - 1)) <= 12 } ?? false
                    both["helperMinX"] = frame.map { Double($0.minX) } ?? NSNull()
                    let drawn = await isDrawn(frame, blue: true, savingAs: "G1-two-dividers.png", in: run.folder)
                    both["helperDrawn"] = drawn ?? NSNull()
                    both["coveredBy"] = coveringWindows(frame)
                    let after = ProbeEvents.ownFrames()
                    both["dividerWidthsAfter"] = ["nookbar.probe.E", "nookbar.probe.D"].map { key in
                        after[key].map { Double($0.width) } ?? -1
                    }
                    // Without a frame, the picture is searched whole: an item that is still drawn shows somewhere.
                    let seenOn = await squareOnDisplays(blue: true, savingAs: "G1-two-dividers", in: run.folder)
                    both["helperListed"] = frame != nil
                    both["helperSeenOnDisplays"] = seenOn
                    if seenOn.first == false { both["hidesHelperOnMainDisplay"] = true }
                    if !seenOn.isEmpty && !seenOn.contains(true) { both["hidesHelper"] = true }
                } else {
                    both["skipped"] = "the helper's item was not left of both dividers"
                }
                second.length = 1
                divider.length = 1

                result.measurements = [
                    "appKitMaximum": appKitMaximum(since: started) ?? NSNull(),
                    "lengthReadBackAt10001": readBackAbove,
                    "helperBackAtStartAt10001": droppedAbove,
                    "longestWorkingLength": threshold,
                    "menuBarWidths": ProbeGuard.menuBars.map { Double($0.width) },
                    "helperHiddenAtLength": hiddenAt ?? NSNull(),
                    "helperStartMinX": Double(start.minX),
                    "appMenusMaxX": appMenusMaxX() ?? NSNull(),
                    "twoDividers": both,
                    "samples": samples,
                ]
                if both["hidesHelper"] as? Bool == true {
                    result.verdict = .yes
                    result.reason =
                        "two \(Int(threshold)) pt dividers hide the helper's item on every display; one divider works up to \(Int(threshold)) pt"
                } else if both["hidesHelperOnMainDisplay"] as? Bool == true {
                    result.verdict = .partial
                    result.reason =
                        "two \(Int(threshold)) pt dividers hide the helper's item on the main display only; a smaller display still shows it; one divider works up to \(Int(threshold)) pt"
                } else if let hiddenAt {
                    result.verdict = .yes
                    result.reason =
                        "a \(Int(hiddenAt)) pt divider hides the helper's item; one divider works up to \(Int(threshold)) pt"
                } else if threshold > 0 {
                    result.verdict = .partial
                    result.reason =
                        "one divider works up to \(Int(threshold)) pt, longer ones are dropped, and the helper's item stayed drawn"
                } else {
                    result.verdict = .no
                    result.reason = "no divider length moved the helper's item"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// Whether the menu bar draws the helper's blue (or the probe's red) square at the centre of `frame`, from
        /// pictures of that display's menu bar: not drawn only when two pictures 400 ms apart both miss it, since a
        /// picture taken while the bar still slides can miss an item that is there. Nil when there is no picture.
        static func isDrawn(_ frame: CGRect?, blue: Bool, savingAs name: String? = nil, in folder: URL) async -> Bool? {
            guard let frame, let bar = ProbeGuard.menuBars.first(where: { $0.intersects(frame) }) else { return nil }
            var answered = false
            for attempt in 0..<2 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(400)) }
                guard let image = try? await SCScreenshotManager.captureImage(in: bar) else { continue }
                answered = true
                if attempt == 0, let name { try? png(image)?.write(to: folder.appending(path: name)) }
                let seen = hasColor(image, at: frame, in: bar) { color in
                    blue
                        ? color.blueComponent > 0.7 && color.redComponent < 0.35 && color.greenComponent < 0.35
                        : color.redComponent > 0.75 && color.greenComponent < 0.35 && color.blueComponent < 0.35
                }
                if seen { return true }
            }
            return answered ? false : nil
        }

        /// For each display, in `NSScreen.screens` order, whether its menu bar shows the blue (or red) square anywhere:
        /// a square of 16 pt shows as at least 100 matching pixels in a 2-pixel grid. The pictures are kept as
        /// `<prefix>-display<n>.png`.
        static func squareOnDisplays(blue: Bool, savingAs prefix: String, in folder: URL) async -> [Bool] {
            var seenOn: [Bool] = []
            for (index, bar) in ProbeGuard.menuBars.enumerated() {
                guard let image = try? await SCScreenshotManager.captureImage(in: bar) else { continue }
                try? png(image)?.write(to: folder.appending(path: "\(prefix)-display\(index).png"))
                seenOn.append(showsSquare(image, blue: blue))
            }
            return seenOn
        }

        /// Whether a picture shows the blue (or red) square anywhere: at least 100 matching pixels in a 2-pixel grid.
        static func showsSquare(_ image: CGImage, blue: Bool) -> Bool {
            var matches = 0
            let bitmap = NSBitmapImageRep(cgImage: image)
            for y in stride(from: 0, to: image.height, by: 2) {
                for x in stride(from: 0, to: image.width, by: 2) {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    let match =
                        blue
                        ? color.blueComponent > 0.7 && color.redComponent < 0.35 && color.greenComponent < 0.35
                        : color.redComponent > 0.75 && color.greenComponent < 0.35 && color.blueComponent < 0.35
                    if match { matches += 1 }
                }
            }
            return matches >= 100
        }

        /// The owners of on-screen windows, other than the menu bar itself, that cover the centre of `frame`.
        private static func coveringWindows(_ frame: CGRect?) -> [String] {
            guard let frame,
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
            else { return [] }
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
            return windows.compactMap { window in
                guard let layer = window[kCGWindowLayer as String] as? Int, layer > menuLevel,
                    let owner = window[kCGWindowOwnerName as String] as? String, owner != "Window Server",
                    let bounds = window[kCGWindowBounds as String] as? [String: Double],
                    CGRect(
                        x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0,
                        height: bounds["Height"] ?? 0
                    ).contains(centre)
                else { return nil }
                return owner
            }
        }

        /// The right edge of the frontmost app's menus, in Quartz points; G1 and G10 read it.
        static func appMenusMaxX() -> Double? {
            guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
            let application = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(application, 0.5)
            guard let bar = ProbeMenuBar.element(application, kAXMenuBarAttribute) else { return nil }
            return ProbeMenuBar.elements(bar, kAXChildrenAttribute).compactMap(ProbeMenuBar.frame).map {
                Double($0.maxX)
            }
            .max()
        }

        /// G3 (D4): what the accessibility extras menu bars list, for every app, and whether the probe's own items
        /// are there under the pid that made them. Titles go into this file only (R5).
        static func accessibility(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G3", verdict: .error, reason: "")
            do {
                let helper = try await run.helper()
                _ = run.statusItem(title: "P")
                _ = try await helper.send("item H")
                await ProbeEvents.waitForOwnItems(["nookbar.probe.P", Self.helperItem])
                let readings = ProbeMenuBar.items(includingNookBar: true)
                let others = readings.filter { $0.bundleID != ProbeMenuBar.nookBarID }
                let probeItem = readings.first { $0.identifier == "nookbar.probe.P" }
                let helperItem = readings.first { $0.identifier == Self.helperItem }
                func count(_ field: (MenuBarItemReading) -> Any?) -> Int { others.filter { field($0) != nil }.count }
                result.measurements = [
                    "otherApps": Set(others.map(\.bundleID)).count,
                    "otherItems": others.count,
                    "itemsPerApp": Dictionary(grouping: others, by: \.bundleID).mapValues(\.count),
                    "fieldsPresent": [
                        "role": count(\.role), "subrole": count(\.subrole), "identifier": count(\.identifier),
                        "title": count(\.title), "description": count(\.detail), "frame": count(\.frame),
                    ],
                    "probeItemFound": probeItem?.frame != nil,
                    "probeItemPidIsProbe": probeItem?.pid == getpid(),
                    "helperItemFound": helperItem?.frame != nil,
                    "helperItemPidIsHelper": helperItem?.pid == helper.pid,
                    "items": readings.map(describe),
                ]
                let named = others.filter { $0.frame != nil && ($0.identifier ?? $0.title ?? $0.detail) != nil }
                if !named.isEmpty, probeItem?.pid == getpid(), helperItem?.pid == helper.pid {
                    result.verdict = .yes
                    result.reason =
                        "\(named.count) of \(others.count) other items have a frame and a name; own items sit under their pid"
                } else if !others.isEmpty {
                    result.verdict = .partial
                    result.reason = "other items are listed, but names, frames or the own items' pids are missing"
                } else {
                    result.verdict = .no
                    result.reason = "no other app's item is listed"
                }
            } catch {
                result.reason = "\(error)"
            }
            return result
        }

        /// G7 (D8): the menu bar of each display through ScreenCaptureKit, with the probe's item drawn as a red square
        /// that the pictures must show.
        static func capture(_ run: ProbeRun) async -> ProbeResult {
            var result = ProbeResult(name: "G7", verdict: .error, reason: "")
            let item = run.statusItem(title: "P")
            item.button?.title = ""
            item.button?.image = redSquare()
            await ProbeEvents.waitForOwnItems(["nookbar.probe.P"])
            let probeFrame = ProbeEvents.ownFrames()["nookbar.probe.P"]
            var displays: [[String: Any]] = []
            var foundRed = false
            for (index, bar) in ProbeGuard.menuBars.enumerated() {
                do {
                    let image = try await SCScreenshotManager.captureImage(in: bar)
                    let name = "G7-display\(index).png"
                    try png(image)?.write(to: run.folder.appending(path: name))
                    var display: [String: Any] = [
                        "file": name, "points": [Double(bar.width), Double(bar.height)],
                        "pixels": [image.width, image.height],
                        "scale": Double(image.width) / Double(bar.width),
                    ]
                    // The whole picture is searched: right after another probe, the menu bar can still be moving, so
                    // the item need not be drawn where Accessibility last put it.
                    let red = showsSquare(image, blue: false)
                    display["probeItemRed"] = red
                    foundRed = foundRed || red
                    if let probeFrame, bar.intersects(probeFrame) {
                        display["redAtAccessibilityFrame"] = hasColor(image, at: probeFrame, in: bar) { color in
                            color.redComponent > 0.75 && color.greenComponent < 0.35 && color.blueComponent < 0.35
                        }
                    }
                    displays.append(display)
                } catch {
                    displays.append(["error": "\(error)"])
                }
            }
            result.measurements = ["displays": displays, "probeItemFrameFound": probeFrame != nil]
            if foundRed {
                result.verdict = .yes
                result.reason = "each menu bar was captured at pixel scale, and the probe's red item is in the picture"
            } else if displays.contains(where: { $0["file"] != nil }) {
                result.verdict = .partial
                result.reason = "the menu bars were captured, but the probe's red item was not found in them"
            } else {
                result.reason = "ScreenCaptureKit captured no menu bar"
            }
            return result
        }

        static func png(_ image: CGImage) -> Data? {
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }

        /// The probe's own item drawn as a red square, which pictures of the menu bar can find.
        static func redSquare() -> NSImage {
            ProbeHelper.square(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        }

        /// Whether a pixel at the centre of `frame` passes `test`, in a picture of `bar` (both in Quartz points).
        private static func hasColor(
            _ image: CGImage, at frame: CGRect, in bar: CGRect, test: (NSColor) -> Bool
        ) -> Bool {
            let bitmap = NSBitmapImageRep(cgImage: image)
            let scale = CGFloat(image.width) / bar.width
            let x = Int((frame.midX - bar.minX) * scale)
            let y = Int((frame.midY - bar.minY) * scale)
            for dx in -1...1 {
                for dy in -1...1 {
                    if let color = bitmap.colorAt(x: x + dx, y: y + dy)?.usingColorSpace(.sRGB), test(color) {
                        return true
                    }
                }
            }
            return false
        }

        private static func describe(_ reading: MenuBarItemReading) -> [String: Any] {
            [
                "bundleID": reading.bundleID, "pid": Int(reading.pid), "role": reading.role ?? NSNull(),
                "subrole": reading.subrole ?? NSNull(), "identifier": reading.identifier ?? NSNull(),
                "title": reading.title ?? NSNull(), "description": reading.detail ?? NSNull(),
                "frame": reading.frame.map { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] }
                    ?? NSNull(),
            ]
        }

        /// The maximum AppKit names when a status item's length is set above it ("maximum is 10000"), from this
        /// process's log since `start`.
        private static func appKitMaximum(since start: Date) -> Int? {
            guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
                let entries = try? store.getEntries(at: store.position(date: start))
            else { return nil }
            for entry in entries {
                guard let message = (entry as? OSLogEntryLog)?.composedMessage,
                    let range = message.range(of: "maximum is ")
                else { continue }
                return Int(message[range.upperBound...].prefix { $0.isNumber })
            }
            return nil
        }
    }
#endif
