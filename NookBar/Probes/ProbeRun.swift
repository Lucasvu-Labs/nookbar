#if DEBUG
    import AppKit
    import NookBarPlatform

    /// What one `make probes` run owes when it ends, however it ends (SPEC-FURL-2026-11-03-003 R4, INV4): its status
    /// items, its helper process and anything else a probe registers are undone in reverse order, also on SIGTERM.
    @MainActor
    final class ProbeRun {
        let folder: URL
        /// NookBar's defaults keys before the run; the keys added since are removed on every way out (R5).
        let keysBefore = NookBarDefaults.keys()
        private var cleanups: [() -> Void] = []
        private var termination: TerminationSignal?
        /// The status items the probe itself created and has not removed yet.
        private(set) var ownItems: [NSStatusItem] = []

        init(folder: URL) {
            self.folder = folder
            // S0's probes quit on SIGTERM only, as they did when they were measured.
            termination = TerminationSignal(signals: [SIGTERM]) { [weak self] _ in
                ProbeEvents.releasePressed()
                self?.cleanUp()
                _ = self?.removeAddedKeys()
                exit(1)
            }
        }

        /// Removes the defaults keys added since the run began, such as AppKit's item positions, and returns them.
        func removeAddedKeys() -> Set<String> {
            let added = NookBarDefaults.keys().subtracting(keysBefore)
            NookBarDefaults.remove(added)
            return added
        }

        /// Runs `action` when the run ends; the last one registered runs first.
        func onCleanup(_ action: @escaping () -> Void) {
            cleanups.append(action)
        }

        func cleanUp() {
            while let action = cleanups.popLast() { action() }
        }

        /// A status item of the probe itself, titled `title`, removed when the run ends.
        func statusItem(title: String, length: CGFloat = NSStatusItem.variableLength) -> NSStatusItem {
            let item = NSStatusBar.system.statusItem(withLength: length)
            item.button?.title = title
            item.button?.setAccessibilityIdentifier("nookbar.probe." + title)
            item.autosaveName = "nookbar.probe." + title + "." + UUID().uuidString.prefix(8)
            ownItems.append(item)
            onCleanup { [weak self] in self?.remove(item) }
            return item
        }

        func remove(_ item: NSStatusItem) {
            guard let index = ownItems.firstIndex(where: { $0 === item }) else { return }
            NSStatusBar.system.removeStatusItem(item)
            ownItems.remove(at: index)
        }

        /// The helper process, ready for commands, stopped when the run ends.
        func helper() async throws -> ProbeHelperClient {
            let client = try ProbeHelperClient()
            onCleanup { client.stop() }
            try await client.ready()
            return client
        }
    }

    /// NookBar's own defaults, which AppKit may write while the probes run (R5).
    enum NookBarDefaults {
        private static let domain = ProbeMenuBar.nookBarID as CFString

        static func keys() -> Set<String> {
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            let list = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            return Set((list as? [String]) ?? [])
        }

        /// Removes keys that the run added; never a key that was there before it.
        static func remove(_ keys: Set<String>) {
            for key in keys {
                CFPreferencesSetValue(key as CFString, nil, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            }
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
    }

    /// The restore check (R4, R5): other apps' items before and after the run, and NookBar's leftovers.
    enum ProbeRestore {
        static func result(
            before: [MenuBarItemReading], after: [MenuBarItemReading], nookBarItemsAfter: Int, ownItemsAfter: Int,
            addedKeys: Set<String>
        ) -> ProbeResult {
            let earlier = grouped(before)
            let later = grouped(after)
            var missing: [String] = []
            var moved: [[String: Any]] = []
            var added: [[String: Any]] = []
            var largest: CGFloat = 0
            for (identity, readings) in earlier {
                // Items without a name share an identity, such as the system's privacy indicators, which come and go:
                // each earlier item takes the later one of its width that lies nearest, so that one that appears
                // during the run does not shift the others' match.
                var matches = later[identity] ?? []
                for (index, reading) in readings.enumerated() {
                    let label = reading.bundleID + "#\(index)"
                    guard let old = reading.frame else {
                        if matches.isEmpty { missing.append(label) } else { matches.removeFirst() }
                        continue
                    }
                    guard let nearest = nearest(to: old, in: matches), let new = matches[nearest].frame else {
                        missing.append(label)
                        continue
                    }
                    matches.remove(at: nearest)
                    let delta = max(
                        abs(old.minX - new.minX), abs(old.minY - new.minY), abs(old.width - new.width),
                        abs(old.height - new.height))
                    largest = max(largest, delta)
                    if delta > 1 {
                        moved.append([
                            "item": label, "delta": Double(delta), "before": ProbeValues.rectangle(old),
                            "after": ProbeValues.rectangle(new),
                        ])
                    }
                }
                added += matches.map(describeAdded)
            }
            for (identity, readings) in later where earlier[identity] == nil {
                added += readings.map(describeAdded)
            }
            let measurements: [String: Any] = [
                "otherItemsBefore": before.count,
                "otherItemsAfter": after.count,
                "missing": missing.sorted(),
                "moved": moved,
                "addedDuringRun": added,
                "largestDelta": Double(largest),
                "nookBarItemsAfter": nookBarItemsAfter,
                "ownItemsAfter": ownItemsAfter,
                "addedDefaultsKeysRemoved": addedKeys.sorted(),
            ]
            if before.isEmpty {
                return ProbeResult(
                    name: "restore", verdict: .error,
                    reason: "Accessibility listed no other app's item before the run, so nothing could be compared",
                    measurements: measurements)
            }
            let clean = missing.isEmpty && moved.isEmpty && nookBarItemsAfter == 0 && ownItemsAfter == 0
            return ProbeResult(
                name: "restore", verdict: clean ? .yes : .no,
                reason: clean
                    ? "every other app's item is back within 1 pt and nothing of the probe is left"
                    : "\(missing.count) missing, \(moved.count) moved, \(nookBarItemsAfter) NookBar items left",
                measurements: measurements)
        }

        /// The index of the reading in `candidates` that lies nearest `frame` among those of its width, within 1 pt, or
        /// among all of them when none has its width.
        private static func nearest(to frame: CGRect, in candidates: [MenuBarItemReading]) -> Int? {
            let framed = candidates.indices.filter { candidates[$0].frame != nil }
            let sameWidth = framed.filter { abs((candidates[$0].frame?.width ?? 0) - frame.width) <= 1 }
            return (sameWidth.isEmpty ? framed : sameWidth).min { first, second in
                abs((candidates[first].frame?.minX ?? 0) - frame.minX)
                    < abs((candidates[second].frame?.minX ?? 0) - frame.minX)
            }
        }

        /// An item that the later reading lists and the earlier one did not, by its app and frame only (R5).
        private static func describeAdded(_ reading: MenuBarItemReading) -> [String: Any] {
            ["bundleID": reading.bundleID, "frame": reading.frame.map(ProbeValues.rectangle) ?? NSNull()]
        }

        /// Readings by identity, each group ordered left to right.
        private static func grouped(_ readings: [MenuBarItemReading]) -> [String: [MenuBarItemReading]] {
            Dictionary(grouping: readings, by: \.identity).mapValues { group in
                group.sorted { ($0.frame?.minX ?? 0) < ($1.frame?.minX ?? 0) }
            }
        }
    }
#endif
