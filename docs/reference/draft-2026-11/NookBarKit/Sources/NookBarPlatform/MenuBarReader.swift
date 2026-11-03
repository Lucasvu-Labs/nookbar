import AppKit
import ApplicationServices
import NookBarCore
import NookBarScannerInterface
import os

/// A status item window as the window server lists it. The window server knows every item, including those
/// pushed out of view, but not what they are called; Accessibility knows names but can hang, so it runs in the
/// FurlScanner service and the two are matched by position.
public struct StatusWindow: Equatable, Sendable {
    public let windowID: UInt32
    public let processID: Int32
    public let frame: CGRect
    /// The status item's autosave name ("Item-0", "Clock"…). macOS shares other processes' window names only with
    /// apps allowed to record the screen.
    public let name: String?

    public init(windowID: UInt32, processID: Int32, frame: CGRect, name: String? = nil) {
        self.windowID = windowID
        self.processID = processID
        self.frame = frame
        self.name = name
    }
}

/// Reads the menu bar: windows from the window server, names from the FurlScanner service, or from this process
/// within a short budget when the service does not answer.
public struct SystemMenuBarReader: MenuBarReading {
    private let scanner: ScannerServiceClient

    public init(scanner: ScannerServiceClient = ScannerServiceClient()) {
        self.scanner = scanner
    }

    public func scan(appKitControls: [ControlItem: CGRect]) async -> MenuBarScan {
        let started = ContinuousClock.now
        let ownPID = getpid()
        var windows = Self.statusWindows()
        let processIDs = Self.candidateProcessIDs(windows: windows)
        var elements = await scanner.scan(processIDs: processIDs)
        let hasExternalElements = elements?.contains(where: { $0.processID != ownPID }) ?? false
        if elements == nil || !hasExternalElements {
            if let inProcess = await Self.scanInProcess(processIDs), !inProcess.isEmpty {
                elements = inProcess
            }
        }
        let hasExternalWindows = windows.contains(where: { $0.processID != ownPID })
        let hasAnyExternal =
            hasExternalWindows || (elements?.contains(where: { $0.processID != ownPID }) ?? false)
        if !hasAnyExternal {
            windows.append(
                contentsOf: Self.runningAccessoryMenuBarWindows(ownPID: ownPID, appKitControls: appKitControls))
        }
        let owners = Set(processIDs + windows.map(\.processID) + (elements ?? []).map(\.processID))
        let apps = Dictionary(
            owners.compactMap { pid in NSRunningApplication(processIdentifier: pid).map { (pid, $0) } },
            uniquingKeysWith: { first, _ in first })
        let result = StatusItemMatcher.scan(
            windows: windows, elements: elements ?? [], appKitControls: appKitControls, ownPID: ownPID,
            bundleIdentifier: { apps[$0]?.bundleIdentifier }, appName: { apps[$0]?.localizedName })
        let positions = ControlItem.allCases.map { role in result.controls[role].map { "\(Int($0.minX))" } ?? "?" }
        FurlLog.scan.info(
            "\(result.items.count) items, \(elements?.count ?? 0) named; Furl's own at \(positions.joined(separator: " "), privacy: .public); in \(ContinuousClock.now - started, privacy: .public)"
        )
        return result
    }

    public func frame(ofWindow windowID: UInt32) -> CGRect? {
        guard windowID != 0,
            let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(windowID)) as? [[String: Any]],
            let bounds = list.first?[kCGWindowBounds as String] as? NSDictionary,
            let rect = CGRect(dictionaryRepresentation: bounds),
            rect.width <= StatusItemMatcher.widestItem
        else { return nil }
        return rect
    }

    @concurrent
    private static func scanInProcess(_ processIDs: [Int32]) async -> [FurlScannedElement]? {
        let targets = AXIsProcessTrusted() ? processIDs : [getpid()]
        return MenuBarElementReader.elements(of: targets, until: .now + FurlScannerService.scanBudget)
    }

    /// On macOS 27 (`MenuBarAgent`) before Accessibility is granted, discovers real running non-Apple `.accessory`
    /// menu bar apps from `NSWorkspace` and places them between `alwaysHiddenDivider` and `hiddenDivider` so they
    /// can be concealed/revealed immediately, plus an unnamed Control Center sentinel so `identitiesAreStable` stays
    /// `false` until Accessibility is granted (ADR-FURL-2026-10-22-003).
    private static func runningAccessoryMenuBarWindows(
        ownPID: Int32, appKitControls: [ControlItem: CGRect]
    ) -> [StatusWindow] {
        let running = NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, app.processIdentifier > 0, app.processIdentifier != ownPID,
                app.activationPolicy == .accessory,
                let bundle = app.bundleIdentifier
            else { return false }
            let lower = bundle.lowercased()
            if lower.hasPrefix("com.apple.") { return false }
            if lower.hasSuffix(".helper") || lower.contains(".helper.") { return false }
            if let path = app.bundleURL?.path,
                path.contains(".framework/") || path.hasPrefix("/Library/PrivilegedHelperTools/")
            {
                return false
            }
            return true
        }
        var seenBaseBundles: Set<String> = []
        var uniqueApps: [NSRunningApplication] = []
        for app in running {
            guard let bundle = app.bundleIdentifier else { continue }
            let base = bundle.hasSuffix(".debug") ? String(bundle.dropLast(".debug".count)) : bundle
            if seenBaseBundles.insert(base).inserted {
                uniqueApps.append(app)
            }
        }
        let masterMinX = appKitControls[.master]?.minX ?? 1_900
        let rowY = appKitControls[.master]?.minY ?? 0
        let height = appKitControls[.master]?.height ?? 24
        var cursorX = masterMinX - 48
        var windows = uniqueApps.enumerated().map { index, app in
            let width: CGFloat = 28
            let frame = CGRect(x: cursorX, y: rowY, width: width, height: height)
            cursorX -= (width + 4)
            return StatusWindow(
                windowID: UInt32(900_000 + index),
                processID: app.processIdentifier,
                frame: frame,
                name: app.localizedName ?? app.bundleIdentifier
            )
        }
        if let controlCenter = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.controlcenter"
        }) {
            windows.append(
                StatusWindow(
                    windowID: 999_999,
                    processID: controlCenter.processIdentifier,
                    frame: CGRect(x: masterMinX + 40, y: rowY, width: 28, height: height),
                    name: nil
                )
            )
        }
        return windows
    }

    private static let appleMenuBarBundles: Set<String> = [
        "com.apple.controlcenter",
        "com.apple.MenuBarAgent",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.Siri",
        "com.apple.campo",
        "com.apple.TextInputMenuAgent",
        "com.apple.TextInputSwitcher",
        "com.apple.wifi.WiFiAgent",
        "com.apple.AirPlayUIAgent",
    ]

    /// Processes worth asking for `kAXExtrasMenuBarAttribute`, ordered so Furl's own controls, system menu bar hosts
    /// and accessory utilities come before regular apps.
    static func candidateProcessIDs(windows: [StatusWindow]) -> [Int32] {
        var ordered: [Int32] = [getpid()]
        var seen: Set<Int32> = [getpid()]
        for pid in windows.map(\.processID) where seen.insert(pid).inserted {
            ordered.append(pid)
        }
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.processIdentifier > 0 }
        for app in running {
            guard let bundle = app.bundleIdentifier, appleMenuBarBundles.contains(bundle),
                seen.insert(app.processIdentifier).inserted
            else { continue }
            ordered.append(app.processIdentifier)
        }
        for policy in [NSApplication.ActivationPolicy.accessory, .regular] {
            for app in running where app.activationPolicy == policy {
                let bundle = app.bundleIdentifier ?? ""
                if bundle.hasPrefix("com.apple.") && !appleMenuBarBundles.contains(bundle) { continue }
                if bundle.lowercased().hasSuffix(".helper") { continue }
                if seen.insert(app.processIdentifier).inserted {
                    ordered.append(app.processIdentifier)
                }
            }
        }
        return ordered
    }

    /// Every status item window, Furl's included, on every display.
    static func statusWindows() -> [StatusWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == statusLevel,
                let pid = info[kCGWindowOwnerPID as String] as? Int32,
                let number = info[kCGWindowNumber as String] as? UInt32,
                let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds),
                frame.height >= 10, frame.height <= 60, frame.width >= 1
            else { return nil }
            return StatusWindow(
                windowID: number, processID: pid, frame: frame, name: info[kCGWindowName as String] as? String)
        }
    }
}

/// Turns windows and Accessibility elements into Furl's own items and other apps' items with stable IDs.
public enum StatusItemMatcher {
    /// Below this overlap a window and an element are different items (spec section 4.2).
    public static let minimumOverlap: CGFloat = 0.65
    /// Wider windows are other menu bar managers' dividers, not items anyone clicks.
    static let widestItem: CGFloat = 800

    public static func scan(
        windows: [StatusWindow], elements: [FurlScannedElement], appKitControls: [ControlItem: CGRect], ownPID: Int32,
        bundleIdentifier: (Int32) -> String?, appName: (Int32) -> String?
    ) -> MenuBarScan {
        let controls = findControls(windows: windows, elements: elements, appKitControls: appKitControls)
        let row = controls.values.map(\.minY).min() ?? commonRow(windows) ?? commonElementRow(elements)
        let others = windows.filter { window in
            guard window.processID != ownPID, window.frame.width <= widestItem else { return false }
            if let name = window.name, ControlItem.ownNamePrefixes.contains(where: name.hasPrefix) { return false }
            if controls.values.contains(where: { Geometry.intersectionOverUnion($0, window.frame) >= 0.9 }) {
                return false
            }
            return row.map { abs(window.frame.minY - $0) < 3 } ?? true
        }
        let theirs = elements.filter {
            $0.processID != ownPID && $0.identifier?.hasPrefix("com.lucasvu-labs.nookbar.") != true
        }
        let effectiveWindows = others.isEmpty ? windowsFromElements(theirs, row: row, controls: controls) : others
        let items = self.items(
            windows: effectiveWindows, elements: theirs, bundleIdentifier: bundleIdentifier, appName: appName)
        return MenuBarScan(items: items, controls: controls)
    }

    static func commonElementRow(_ elements: [FurlScannedElement]) -> CGFloat? {
        let counts = Dictionary(grouping: elements.map { Int($0.frame.minY) }, by: { $0 }).mapValues(\.count)
        return counts.max { $0.value < $1.value }.map { CGFloat($0.key) }
    }

    /// On macOS 27 (`MenuBarAgent`), status items have no individual `layer == 25` windows; Accessibility elements
    /// provide each item's frame and owner directly (`MenuBarItem.windowID == 0`).
    static func windowsFromElements(
        _ elements: [FurlScannedElement], row: CGFloat?, controls: [ControlItem: CGRect]
    ) -> [StatusWindow] {
        let candidates = elements.filter { element in
            guard element.frame.width >= 1, element.frame.width <= widestItem,
                element.frame.height >= 10, element.frame.height <= 60
            else { return false }
            if controls.values.contains(where: { Geometry.intersectionOverUnion($0, element.frame) >= 0.9 }) {
                return false
            }
            return row.map { abs(element.frame.minY - $0) < 6 } ?? true
        }
        var kept: [FurlScannedElement] = []
        for candidate in candidates.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            if let existingIndex = kept.firstIndex(where: {
                Geometry.intersectionOverUnion($0.frame, candidate.frame) >= minimumOverlap
            }) {
                let existing = kept[existingIndex]
                let candidateHasIdentity =
                    candidate.identifier != nil || candidate.title != nil || candidate.label != nil
                let existingHasIdentity = existing.identifier != nil || existing.title != nil || existing.label != nil
                if candidateHasIdentity && !existingHasIdentity {
                    kept[existingIndex] = candidate
                }
            } else {
                kept.append(candidate)
            }
        }
        return kept.map { element in
            StatusWindow(
                windowID: 0, processID: element.processID, frame: element.frame,
                name: element.identifier ?? element.title ?? element.label)
        }
    }

    /// ADR-FURL-2026-10-22-003: never by process, since Control Center owns every item window on macOS 26.
    /// Furl's own items: by window name when macOS shares it, by accessibility identifier, or as AppKit reports
    /// them when those positions are real (before macOS 26 they are; since, AppKit puts them all at one spot).
    static func findControls(
        windows: [StatusWindow], elements: [FurlScannedElement], appKitControls: [ControlItem: CGRect]
    ) -> [ControlItem: CGRect] {
        var found: [ControlItem: CGRect] = [:]
        for role in ControlItem.allCases {
            if let window = windows.first(where: { $0.name == role.autosaveName }) {
                found[role] = window.frame
            } else if let element = elements.first(where: { $0.identifier == role.accessibilityIdentifier }) {
                found[role] = element.frame
            }
        }
        if found.count == ControlItem.allCases.count {
            return found
        }
        if let master = found[.master] {
            var synthesized = found
            let hidden =
                synthesized[.hiddenDivider]
                ?? CGRect(x: master.minX - 12, y: master.minY, width: 9, height: master.height)
            synthesized[.hiddenDivider] = hidden
            if synthesized[.alwaysHiddenDivider] == nil {
                synthesized[.alwaysHiddenDivider] = CGRect(
                    x: min(0, hidden.minX - 10_000), y: hidden.minY, width: 9, height: hidden.height)
            }
            return synthesized
        }
        if appKitPositionsAreReal(appKitControls) {
            let normalizedAppKit = normalizedAppKitControls(appKitControls)
            if found.isEmpty {
                return normalizedAppKit
            }
            for (role, rect) in normalizedAppKit where found[role] == nil {
                found[role] = rect
            }
        }
        return found
    }

    /// On macOS 27 (`MenuBarAgent`), expanding `hiddenDivider` grows its in-process `NSStatusBarWindow` without
    /// shifting `alwaysHiddenDivider`'s placeholder window; anchoring left of `master` preserves their real order.
    private static func normalizedAppKitControls(_ controls: [ControlItem: CGRect]) -> [ControlItem: CGRect] {
        guard let master = controls[.master], let hidden = controls[.hiddenDivider],
            let always = controls[.alwaysHiddenDivider],
            hidden.width > 40 || always.width > 40 || (always.minX > hidden.minX && always.maxX <= hidden.maxX)
        else { return controls }
        var normalized = controls
        let collapsedHidden = CGRect(x: master.minX - 12, y: hidden.minY, width: 12, height: hidden.height)
        let alwaysWidth = min(max(always.width, 9), 12)
        let collapsedAlways = CGRect(
            x: min(always.minX, collapsedHidden.minX - alwaysWidth), y: always.minY, width: alwaysWidth,
            height: always.height)
        normalized[.hiddenDivider] = collapsedHidden
        normalized[.alwaysHiddenDivider] = collapsedAlways
        return normalized
    }

    /// AppKit's own frames are placeholders when they all sit at one spot, as they do since macOS 26.
    public static func appKitPositionsAreReal(_ controls: [ControlItem: CGRect]) -> Bool {
        guard controls.count == ControlItem.allCases.count else { return false }
        return Set(controls.values.map { Int($0.minX) }).count == controls.count
    }

    /// Without Furl's own items to go by, the row most status items share is the menu bar's.
    static func commonRow(_ windows: [StatusWindow]) -> CGFloat? {
        let counts = Dictionary(grouping: windows.map { Int($0.frame.minY) }, by: { $0 }).mapValues(\.count)
        return counts.max { $0.value < $1.value }.map { CGFloat($0.key) }
    }

    public static func items(
        windows: [StatusWindow], elements: [FurlScannedElement], bundleIdentifier: (Int32) -> String?,
        appName: (Int32) -> String?
    ) -> [MenuBarItem] {
        var positions: [String: Int] = [:]
        var used = Set<ObjectIdentifier>()
        return windows.sorted { $0.frame.minX < $1.frame.minX }.map { window in
            // Since macOS 26 Control Center hosts every app's items, so elements of any process may match.
            let element =
                elements
                .filter { !used.contains(ObjectIdentifier($0)) }
                .map { ($0, Geometry.intersectionOverUnion($0.frame, window.frame)) }
                .filter { $0.1 >= minimumOverlap }
                .max { $0.1 < $1.1 }?.0
            if let element { used.insert(ObjectIdentifier(element)) }
            // The element's own process is the item's app; since macOS 26 the window belongs to Control Center.
            let owner = element?.processID ?? window.processID
            let bundle = bundleIdentifier(owner) ?? appName(owner) ?? "pid.\(owner)"
            let title = displayName(element: element, windowName: window.name, appName: appName(owner) ?? bundle)
            // Items Control Center hosts for other apps are told apart by their own names.
            let hosted = bundle == "com.apple.controlcenter"
            let key = element?.identifier ?? (hosted ? element?.title ?? element?.label ?? window.name : nil)
            let slot = bundle + "/" + (key ?? "")
            let position = positions[slot, default: 0]
            positions[slot] = position + 1
            let name = key.map { position > 0 ? "\($0) \(position + 1)" : $0 }
            return MenuBarItem(
                id: MenuBarItem.makeID(bundleIdentifier: bundle, name: name, position: position),
                bundleIdentifier: bundle, title: title, windowID: window.windowID, ownerPID: owner,
                frame: window.frame,
                isFixed: element.map {
                    FixedItems.isFixed(bundleIdentifier: bundle, axIdentifier: $0.identifier, title: title)
                }
                    ?? (window.name == "Clock" || window.name?.hasPrefix("BentoBox") == true))
        }
    }

    /// The item's own label or title when it has one, then its window's name, else the app's name. Apple's
    /// Control Center modules describe themselves ("Wi‑Fi", "Battery"); many other apps leave both empty.
    static func displayName(element: FurlScannedElement?, windowName: String?, appName: String) -> String {
        if let label = element?.label, label.count <= 60 { return label }
        if let title = element?.title, title.count <= 60 { return title }
        if let windowName, !windowName.hasPrefix("Item-"), windowName.count <= 60 { return windowName }
        return appName
    }
}
