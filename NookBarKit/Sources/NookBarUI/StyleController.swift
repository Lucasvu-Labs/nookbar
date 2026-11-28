import Foundation
import NookBarCore
import Observation

/// The menu bar's style (STYLE-01 to STYLE-08, STYLE-10 to STYLE-15; slice 11): one overlay per styled display, at the
/// menu bar's level behind the Window Server's menu bar window, made, moved, drawn again and closed only when something
/// changed; hidden on a display whose menu bar is not shown, when the window list cannot be read, or when it stands in
/// front of its menu bar; and Settings › Appearance's edits, contrast and notes. It changes no system setting: the
/// style lives in `settings.json` alone.
@MainActor
@Observable
public final class StyleController {
    /// What Settings › Appearance edits: the shared style, or one display's own.
    public enum Target: Hashable, Sendable {
        case shared
        case display(DisplayKey)
    }

    /// A note Settings shows beside the fill (R10).
    public enum Note: Hashable, Sendable {
        /// Reduce Transparency or Increase Contrast is on and the fill is a material or Liquid Glass: macOS draws it
        /// opaque.
        case opaqueMaterials
        /// Pills are on, and NookBar cannot read the items' frames without Accessibility (R4.d of slice 14).
        case pillsNeedAccessibility
        /// Split Bar is on, and NookBar cannot read menus or item frames without Accessibility (`SPEC-002` R2.c).
        case splitNeedsAccessibility
        /// Measure the Menu Bar is on, and Screen Recording is not granted (R5.b of slice 14).
        case measureNeedsScreenRecording
        /// Measure the Menu Bar took no picture, as right after Screen Recording was granted (R5.c of slice 14).
        case measureUnknown
    }

    /// A display the picker lists: one connected now, or one with a saved style that is not.
    public struct DisplayChoice: Hashable, Sendable {
        public var key: DisplayKey
        public var name: String?
        public var connected: Bool
    }

    /// How long NookBar waits after ordering an overlay in before it reads the window list, and how many times it reads
    /// it for an overlay the list does not show yet: the Window Server lists a new window some 50 ms after the order
    /// (2026-11-10), so at most 500 ms in all (R2).
    static let orderSettle: Duration = .milliseconds(50)
    static let orderReads = 10
    /// The second look after a change of Space (R9.e).
    static let spaceSettle: Duration = .seconds(1)

    public private(set) var settings: StyleSettings
    public var target: Target = .shared
    /// The contrast of the edited fill with the bar's items (R5).
    public private(set) var contrast: ContrastState = .unknown
    /// The displays, by their place among the displays from 1, whose overlay stood in front of the menu bar (R2).
    public private(set) var coveredDisplays: [Int] = []
    public private(set) var options: AccessibilityOptions
    /// The looks drawn after the launch's rebuild, and the fades among them (R6.a).
    public private(set) var appliedAfterLaunch = 0
    public private(set) var transitions = 0

    @ObservationIgnored public var onEvent: ((StyleEvent) -> Void)?
    /// The second look after a change of Space, the look again for an unlisted overlay, and the contrast's sample.
    @ObservationIgnored var pendingLook: Task<Void, Never>?
    @ObservationIgnored var pendingCheck: Task<Void, Never>?
    @ObservationIgnored var pendingContrast: Task<Void, Never>?

    @ObservationIgnored private let store: any SettingsStoring
    @ObservationIgnored private let windows: any MenuLevelWindowReading
    @ObservationIgnored private let displays: () -> [DisplayMetrics]
    @ObservationIgnored private let makeOverlay: (DisplayMetrics, Int) -> any StyleOverlayHosting
    @ObservationIgnored private let darkBar: () -> Bool
    @ObservationIgnored private let readOptions: () -> AccessibilityOptions
    @ObservationIgnored private let wallpaper: (any WallpaperSampling)?
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    /// Each display's overlay, by its UUID, or by its frame when it has none.
    private struct Overlay {
        let host: any StyleOverlayHosting
        var index: Int
        var look: OverlayLook
        var frame: ScreenRect
    }

    @ObservationIgnored private var overlays: [String: Overlay] = [:]
    @ObservationIgnored private var started = false
    @ObservationIgnored private var covered: Set<String> = []
    @ObservationIgnored private var coveredLogged: Set<String> = []
    @ObservationIgnored private var notListedLogged: Set<String> = []
    @ObservationIgnored private var barHidden: [String: Bool] = [:]
    @ObservationIgnored private var unreadableLogged = false
    /// Each display's wallpaper sample for the contrast check (R11), by overlay key: nil inside when the
    /// strip could not be read.
    @ObservationIgnored private var backdropSamples: [String: Double?] = [:]
    /// Counts the times the samples were dropped, so that a read begun before is not kept.
    @ObservationIgnored private var backdropGeneration = 0
    /// The frames the pills go behind, from the last reading, in the coordinates of events (R4 of slice 14).
    @ObservationIgnored private var itemFrames: [ScreenRect] = []
    /// Set when zones collapsed/expanded while `layoutMode == .fullBar`, so entering `.splitBar` or `.pills` refreshes (`U3`).
    @ObservationIgnored private var itemFramesStale = false
    /// A zone showed or hid and no reading has been taken since: the next one, whoever asked for it, morphs the
    /// capsules, so a scan that answers before the zone change's own read does not snap them (fx-47).
    @ObservationIgnored private var zoneChangePending = false
    /// Frontmost app menu right edge in event coordinates (`SPEC-FURL-2026-11-18-002` R2).
    @ObservationIgnored private var currentMenusEnd: Double?
    /// Whether NookBarScanner could read the items in the last reading, nil before the first: without it pills draw
    /// nothing and Settings says why (R4.d).
    public private(set) var itemsTrusted: Bool?
    /// The pills' one reading after the zones changed (R4.c).
    @ObservationIgnored public private(set) var pendingPillRead: Task<Void, Never>?
    /// A reading of the bar now, which the composition root gives: the pills' read after a zone change (R4.c).
    @ObservationIgnored public var readBar: (() async -> MenuBarReading?)?
    /// Whether any of NookBar's items is drawn in the menu bar, which the composition root gives: a trusted reading
    /// with none of them is then one macOS gave mid-transition or under a screenshot (ADR-FURL-2026-11-26-005).
    @ObservationIgnored public var expectsOwnItemInReading: () -> Bool = { false }
    /// How many times the pills read the bar again after one trusted reading without NookBar's items, before they
    /// take such a reading (R2 of SPEC-FURL-2026-11-28-001, SCAN-08).
    public static let mostReadsAgain = 3
    /// The reads again in the current episode of readings without NookBar's items; only a reading that holds them ends
    /// the episode, so readings from outside and zone changes never restart the count (R2.b).
    @ObservationIgnored private var readsAgain = 0
    /// The bar's strip as Screen Recording sees it without NookBar's windows (R5): its mean luminance, or nil.
    @ObservationIgnored public var measureBar: ((ScreenRect) async -> Double?)?
    /// Screen Recording, read without a prompt (ADR-FURL-2026-11-16-001).
    @ObservationIgnored public var screenRecordingGranted: () -> Bool = { false }
    /// Screen Recording as last read: at launch, when the pane shows and when the permission changes (R5.b).
    public private(set) var screenRecording = false
    /// The last measure of the bar gave nothing (R5.c).
    public private(set) var measureFailed = false
    @ObservationIgnored private var lastPills: (count: Int, displays: Int)?
    @ObservationIgnored private var lastOverlays: (count: Int, displays: Int)?
    @ObservationIgnored private var lastOrder: (behind: Int, of: Int)?
    /// The menu bar window each display had when last seen, so that an overlay hidden with its bar keeps its frame
    /// and look, and shows again with nothing drawn anew (Idempotency).
    @ObservationIgnored private var barWindows: [String: ScreenRect] = [:]

    /// `makeOverlay` makes a display's overlay at the menu level it is given; `darkBar` says whether the bar's items are
    /// white; `options` reads the accessibility display options; `wallpaper`, when there is one, samples the wallpaper
    /// strip for the contrast check.
    public init(
        store: any SettingsStoring, windows: any MenuLevelWindowReading, displays: @escaping () -> [DisplayMetrics],
        makeOverlay: @escaping (DisplayMetrics, Int) -> any StyleOverlayHosting, darkBar: @escaping () -> Bool,
        options: @escaping () -> AccessibilityOptions, wallpaper: (any WallpaperSampling)?,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.store = store
        self.windows = windows
        self.displays = displays
        self.makeOverlay = makeOverlay
        self.darkBar = darkBar
        readOptions = options
        self.wallpaper = wallpaper
        self.sleep = sleep
        settings = store.settings.appearance
        self.options = options()
    }

    /// The launch (R7.a, R7.d): the windows of a NookBar at the menu level found before NookBar makes its own, as a
    /// copy killed with `kill -9` would leave, then the overlays and a line with both.
    public func start() {
        started = false
        options = readOptions()
        screenRecording = screenRecordingGranted()
        let leftOver = MenuBarPresence.nookBarWindows(in: windows.menuLevelWindows())
        rebuild(.launch)
        started = true
        onEvent?(.started(on: settings.isOn(displays: displays()), overlays: overlays.count, nookBarWindows: leftOver))
    }

    /// Brings the overlays in line with the displays, the style and the window list (R1, R2, R9): an overlay is made,
    /// placed, drawn or closed only when that changed; it shows where its display's menu bar shows and stays behind it.
    public func rebuild(_ cause: StyleCause) {
        // Another display, Space or wake may show another wallpaper: the contrast check reads it again.
        if [.launch, .displays, .wake, .space, .spaceSettled, .reset].contains(cause) {
            forgetBackdrops()
        }
        // With Apple's look and no overlay up, there is nothing to make, check or close: the window list is not read,
        // so that an app coming forward costs nothing with the style off.
        guard settings.mayPaint || !overlays.isEmpty else { return }
        let screens = displays()
        guard settings.isOn(displays: screens) || !overlays.isEmpty else { return }
        let list = windows.menuLevelWindows()
        let presence = MenuBarPresence.read(list, displays: screens)
        let dark = darkBar()
        var wanted: [(id: String, index: Int, display: DisplayMetrics, frame: ScreenRect, look: OverlayLook)] = []
        for (index, display) in screens.enumerated() {
            let style = settings.style(for: display.key)
            let hasNotch = MenuBarGeometry.notchSpan(of: display) != nil
            guard style.paints(hasNotch: hasNotch), StyleGeometry.paints(on: display) else { continue }
            let id = Self.id(of: display)
            if case .shown(let bounds) = presence[index] {
                barWindows[id] = bounds
            }
            let frame = StyleGeometry.overlayFrame(on: display, menuBarWindow: barWindows[id], shadow: style.shadow)
            let barHeight = frame.height - (style.shadow ? StyleShadow.extent : 0)
            let capsules: [ScreenRect]? =
                switch settings.layoutMode {
                case .pills:
                    itemsTrusted == true
                        ? StyleGeometry.pills(
                            frames: itemFrames, overlay: frame, barHeight: barHeight, main: screens[0],
                            display: display, displays: screens)
                        : []
                case .splitBar:
                    itemsTrusted == true
                        ? StyleGeometry.splitCapsules(
                            frames: itemFrames, menusEnd: currentMenusEnd, overlay: frame, barHeight: barHeight,
                            display: display, main: screens[0], displays: screens,
                            horizontalInset: style.horizontalInset, verticalInset: style.verticalInset)
                        : []
                case .fullBar:
                    StyleGeometry.floatingBar(
                        overlay: frame, barHeight: barHeight, horizontalInset: style.horizontalInset,
                        verticalInset: style.verticalInset)
                }
            wanted.append(
                (
                    id, index, display, frame,
                    OverlayLook(
                        style: style, barHeight: barHeight, darkBar: dark, pills: capsules,
                        blackoutNotch: style.blackoutNotch && hasNotch)
                ))
        }
        let wantedIDs = Set(wanted.map(\.id))
        for (id, overlay) in overlays where !wantedIDs.contains(id) {
            overlay.host.close()
            overlays[id] = nil
            forget(id)
        }
        // An edit fades or morphs, and so does a zone showing or hiding; a reading or an app switch with the style
        // unchanged draws at once, with no display link (STYLE-07, R12 of SPEC-FURL-2026-11-28-001).
        let animate = (cause == .edit || cause == .zones) && !options.reduceMotion
        for item in wanted {
            if var overlay = overlays[item.id] {
                if overlay.frame != item.frame {
                    overlay.host.place(item.frame)
                    overlay.frame = item.frame
                }
                if overlay.look != item.look {
                    // Split Bar capsules that merge or split cannot morph, and a cross-fade would double their borders
                    // and backdrops (ADR-FURL-2026-11-26-007): they are drawn at once (R12.c).
                    let countChanged = overlay.look.pills?.count != item.look.pills?.count
                    let fade =
                        animate && overlay.host.isShown
                        && !(cause == .zones && settings.layoutMode == .splitBar && countChanged)
                    overlay.host.apply(item.look, animated: fade)
                    overlay.look = item.look
                    count(fade: fade)
                }
                overlay.index = item.index
                overlays[item.id] = overlay
            } else {
                let host = makeOverlay(item.display, windows.menuLevel)
                host.place(item.frame)
                host.apply(item.look, animated: false)
                count(fade: false)
                overlays[item.id] = Overlay(host: host, index: item.index, look: item.look, frame: item.frame)
            }
        }
        // At launch the line comes when there are overlays; after it, whenever their number or the displays' changes.
        if lastOverlays.map({ $0 != (overlays.count, screens.count) }) ?? !overlays.isEmpty {
            lastOverlays = (overlays.count, screens.count)
            onEvent?(.overlays(overlays.count, of: screens.count, cause: cause))
        }
        // With Pills on, a line whenever the number of pills or of the displays they are on changes (R4).
        if settings.pills {
            let drawn = wanted.compactMap(\.look.pills)
            let pills = (count: drawn.reduce(0) { $0 + $1.count }, displays: drawn.count { !$0.isEmpty })
            if lastPills.map({ $0 != pills }) ?? true {
                lastPills = pills
                onEvent?(.pills(pills.count, displays: pills.displays))
            }
        } else {
            lastPills = nil
        }
        guard list != nil else {
            pendingCheck?.cancel()
            for overlay in overlays.values {
                overlay.host.hide()
            }
            if !unreadableLogged, !overlays.isEmpty {
                unreadableLogged = true
                onEvent?(.windowListUnreadable)
            }
            return
        }
        unreadableLogged = false
        var ordered = false
        for item in wanted {
            guard let overlay = overlays[item.id] else { continue }
            if case .shown = presence[item.index] {
                if barHidden[item.id] == true {
                    onEvent?(.barShown(display: item.index + 1, of: screens.count))
                }
                barHidden[item.id] = false
                if !overlay.host.isShown {
                    overlay.host.show()
                    ordered = true
                }
            } else {
                overlay.host.hide()
                if barHidden[item.id] != true {
                    onEvent?(.barHidden(display: item.index + 1, of: screens.count))
                }
                barHidden[item.id] = true
            }
        }
        // Every overlay on screen is checked again, the ones just ordered in once the window list shows them.
        if ordered || !overlays.isEmpty {
            checkOrderSoon()
        }
    }

    /// A change of Space: a look now and another 1 s later, since the Window Server takes a menu bar away a moment
    /// after the change (R9.e, finding 28).
    public func spaceChanged() {
        rebuild(.space)
        pendingLook?.cancel()
        let sleep = sleep
        pendingLook = Task { @MainActor [weak self] in
            do {
                try await pause(sleep, for: Self.spaceSettle)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.rebuild(.spaceSettled)
        }
    }

    /// The style Settings › Appearance edits: the shared one, or the target display's own, which starts as the shared
    /// one.
    public var editedStyle: MenuBarStyle {
        switch target {
        case .shared: settings.shared
        case .display(let key): settings.ownStyle(for: key) ?? settings.shared
        }
    }

    /// Changes the edited style, saves it and starts the overlays' change at once (R8.a).
    public func edit(_ change: (inout MenuBarStyle) -> Void) {
        let wasPainting = settings.mayPaint
        var style = editedStyle
        change(&style)
        var appearance = settings
        switch target {
        case .shared:
            appearance.set(style, for: nil, name: nil)
        case .display(let key):
            appearance.set(style, for: key, name: displays().first { $0.key == key }?.name)
        }
        save(appearance)
        rebuild(.edit)
        refreshStaleItemFramesIfNeeded(forceLiveRead: !wasPainting && settings.mayPaint)
        refreshContrastSoon()
    }

    /// Styles per display on or off; off edits the shared style again (R4).
    public func setPerDisplay(_ on: Bool) {
        let wasPainting = settings.mayPaint
        var appearance = settings
        appearance.perDisplay = on
        if !on {
            target = .shared
        }
        save(appearance)
        rebuild(.edit)
        refreshStaleItemFramesIfNeeded(forceLiveRead: !wasPainting && settings.mayPaint)
        refreshContrastSoon()
    }

    /// Picks what Settings edits, and checks its contrast.
    public func select(_ target: Target) {
        self.target = target
        refreshContrastSoon()
    }

    /// Use the macOS Look (R7.b): the shared style back to Apple's look and styles per display off, every overlay
    /// closed; the displays' own styles stay saved.
    public func useMacOSLook() {
        var appearance = settings
        appearance.useMacOSLook()
        target = .shared
        save(appearance)
        rebuild(.edit)
        refreshContrastSoon()
    }

    /// After Reset All Settings (R7.g): the style as `settings.json` now has it.
    public func reloadSettings() {
        settings = store.settings.appearance
        target = .shared
        onStyleChanged?()
        if settings.layoutMode == .splitBar {
            onSplitBarEnabled?()
        }
        refreshStaleItemFramesIfNeeded(forceLiveRead: settings.layoutMode.usesItemFrames)
        rebuild(.reset)
        refreshContrastSoon()
    }

    /// Settings › Appearance came on screen: the options and the contrast are read again (R10, R11).
    public func paneShown() {
        screenRecording = screenRecordingGranted()
        accessibilityOptionsChanged()
    }

    /// Screen Recording was granted or taken back (R5 of slice 14): the notes and the contrast check read it again.
    public func screenRecordingChanged() {
        screenRecording = screenRecordingGranted()
        measureFailed = false
        forgetBackdrops()
        refreshContrastSoon()
    }

    /// Reduce Transparency, Increase Contrast or Reduce Motion changed (R10).
    public func accessibilityOptionsChanged() {
        forgetBackdrops()
        options = readOptions()
        refreshContrastSoon()
    }

    /// The notes Settings shows beside the fill (R10), and those of pills and Measure the Menu Bar (R4.d, R5.b, R5.c of
    /// slice 14).
    public var notes: [Note] {
        var notes: [Note] =
            switch editedStyle.fill {
            case .material, .glass: options.opaqueMaterials ? [.opaqueMaterials] : []
            default: []
            }
        if settings.pills, itemsTrusted == false {
            notes.append(.pillsNeedAccessibility)
        }
        if settings.layoutMode == .splitBar, itemsTrusted == false {
            notes.append(.splitNeedsAccessibility)
        }
        if settings.measureMenuBar {
            if !screenRecording {
                notes.append(.measureNeedsScreenRecording)
            } else if measureFailed {
                notes.append(.measureUnknown)
            }
        }
        return notes
    }

    /// A reading of the bar (R4 of slice 14): its stable items' frames for the pills or split bar; the overlays draw
    /// them at once.
    public func itemsRead(_ reading: MenuBarReading, trusted: Bool) {
        take(reading, trusted: trusted, afterZoneChange: false)
    }

    /// Takes a reading for the pills. A trusted reading without NookBar's items while they are drawn keeps the frames
    /// and reads the bar again `pillSettle` later, at most `mostReadsAgain` times in an episode, each logged; after that
    /// such readings are taken. Every other reading, an incomplete one too, is taken at once (R2 of
    /// SPEC-FURL-2026-11-28-001, ADR-FURL-2026-11-26-005).
    private func take(_ reading: MenuBarReading, trusted: Bool, afterZoneChange: Bool) {
        let ownless =
            trusted && expectsOwnItemInReading()
            && !reading.identities.contains(where: { if case .own = $0 { true } else { false } })
        if !ownless {
            readsAgain = 0
        } else if readsAgain < Self.mostReadsAgain, settings.layoutMode.usesItemFrames, settings.mayPaint {
            readsAgain += 1
            onEvent?(.pillsReadAgain(readsAgain, of: Self.mostReadsAgain))
            schedulePillRead(after: Self.pillSettle, afterZoneChange: afterZoneChange)
            return
        }
        itemFramesStale = false
        let morph = afterZoneChange || zoneChangePending
        zoneChangePending = false
        let frames = StyleGeometry.pillFrames(in: reading)
        guard frames != itemFrames || trusted != itemsTrusted else { return }
        itemFrames = frames
        if trusted != itemsTrusted {
            itemsTrusted = trusted
        }
        if settings.layoutMode.usesItemFrames {
            rebuild(morph ? .zones : .items)
        }
    }

    /// Screen-X region on the icon's display whose hidden items just collapsed out of view (`frame.maxX <= beforeX`).
    public struct CollapsedRegion: Equatable, Sendable {
        public var xRange: ClosedRange<Double>
        public var beforeX: Double

        public init(xRange: ClosedRange<Double>, beforeX: Double) {
            self.xRange = xRange
            self.beforeX = beforeX
        }
    }

    /// Zones expanded or collapsed: preserves visible item capsules on screen (pruning only items left of a newly
    /// collapsed boundary on the icon's display) so Split Bar and Pills never flash away before one settled reading
    /// 300 ms later syncs exact coordinates (`Spec V2` R1).
    public func zonesChanged(pruning collapsed: CollapsedRegion? = nil) {
        guard settings.layoutMode.usesItemFrames, settings.mayPaint else {
            itemFramesStale = true
            return
        }
        itemFramesStale = false
        zoneChangePending = true
        if let collapsed {
            let pruned = itemFrames.filter { frame in
                !(collapsed.xRange.contains(frame.midX) && frame.minX < collapsed.beforeX - 4)
            }
            if pruned != itemFrames {
                itemFrames = pruned
                rebuild(.zones)
            }
        }
        schedulePillRead(after: Self.pillSettle, afterZoneChange: true)
    }

    /// Reads the bar for the pills when the frames went stale while they were not drawn, or `forceLiveRead` when painting
    /// or the layout mode just turned them on (ADR-FURL-2026-11-26-005).
    private func refreshStaleItemFramesIfNeeded(forceLiveRead: Bool = false) {
        guard settings.layoutMode.usesItemFrames, settings.mayPaint else { return }
        if itemFramesStale {
            itemFramesStale = false
            itemFrames = []
            schedulePillRead(after: .zero)
        } else if forceLiveRead {
            schedulePillRead(after: .zero)
        }
    }

    private func schedulePillRead(after delay: Duration, afterZoneChange: Bool = false) {
        pendingPillRead?.cancel()
        pendingPillRead = Task { @MainActor [weak self, sleep] in
            if delay > .zero {
                try? await pause(sleep, for: delay)
            }
            guard !Task.isCancelled, let self, let reading = await self.readBar?() else { return }
            // A zone change while the reading was on its way started a newer one: this one is stale.
            guard !Task.isCancelled else { return }
            self.take(reading, trusted: reading.scan.trusted, afterZoneChange: afterZoneChange)
        }
    }

    /// How long after a zone change the pills' reading waits.
    public static let pillSettle: Duration = .milliseconds(300)

    /// Pills on or off (R4 of slice 14).
    public func setPills(_ on: Bool) {
        var appearance = settings
        appearance.pills = on
        save(appearance)
        refreshStaleItemFramesIfNeeded(forceLiveRead: on)
        rebuild(.edit)
    }

    @ObservationIgnored public var onSplitBarEnabled: (() -> Void)?
    /// Notifies `SecondaryBarController` when fill, border, preset, or profile appearance changes (`U8`).
    @ObservationIgnored public var onStyleChanged: (() -> Void)?
    /// Whether any connected display currently has a camera notch (`U9`).
    public var hasNotchedDisplay: Bool {
        MenuBarGeometry.hasNotch(displays())
    }

    /// Sets the global bar layout mode (`SPEC-FURL-2026-11-18-002` R1–R3).
    public func setLayoutMode(_ mode: StyleLayoutMode) {
        guard settings.layoutMode != mode else { return }
        var appearance = settings
        appearance.layoutMode = mode
        save(appearance)
        if mode == .splitBar {
            onSplitBarEnabled?()
        }
        refreshStaleItemFramesIfNeeded(forceLiveRead: mode.usesItemFrames)
        rebuild(.edit)
    }

    /// Whether the currently edited target has any visible fill or border for corners, insets and shadows (`R1.b`).
    public var hasVisibleSurface: Bool {
        editedStyle.fill != .none || editedStyle.borderWidth > 0
    }

    /// Selects a layout mode from UI: switching to Split Bar or Pills while there is no fill or border auto-seeds a
    /// visible glass surface so capsules appear right away (`R1.a`, `R2.a`).
    public func selectLayoutMode(_ mode: StyleLayoutMode) {
        if mode.usesItemFrames, !hasVisibleSurface {
            var style = editedStyle
            style.fill = .glass(.regular, tint: StyleColor(red: 0.14, green: 0.16, blue: 0.24, alpha: 0.55))
            style.cornerRadius = max(style.cornerRadius, 10)
            if style.borderWidth <= 0 {
                style.borderWidth = 1
                style.borderColor = StyleColor(red: 1, green: 1, blue: 1, alpha: 0.18)
            }
            var appearance = settings
            switch target {
            case .shared:
                appearance.set(style, for: nil, name: nil)
            case .display(let key):
                appearance.set(style, for: key, name: displays().first { $0.key == key }?.name)
            }
            let becameSplit = appearance.layoutMode != .splitBar && mode == .splitBar
            appearance.layoutMode = mode
            save(appearance)
            if becameSplit {
                onSplitBarEnabled?()
            }
            refreshStaleItemFramesIfNeeded(forceLiveRead: true)
            rebuild(.edit)
            refreshContrastSoon()
            return
        }
        setLayoutMode(mode)
    }

    /// Updates the frontmost app's menu right edge for Split Menu Bar (`SPEC-FURL-2026-11-18-002` R2).
    public func menusEndChanged(_ end: Double?) {
        guard currentMenusEnd != end else { return }
        currentMenusEnd = end
        if settings.layoutMode == .splitBar {
            rebuild(.items)
        }
    }

    /// Applies a one-click `StylePreset` (`SPEC-FURL-2026-11-18-002` R3).
    public func applyPreset(_ preset: StylePreset) {
        switch target {
        case .shared:
            if preset == .macOSLook {
                useMacOSLook()
                return
            }
            var appearance = settings
            let becameSplit = appearance.layoutMode != .splitBar && preset.layoutMode == .splitBar
            appearance.set(preset.style, for: nil, name: nil)
            appearance.layoutMode = preset.layoutMode
            save(appearance)
            if becameSplit {
                onSplitBarEnabled?()
            }
            refreshStaleItemFramesIfNeeded(forceLiveRead: preset.layoutMode.usesItemFrames)
            rebuild(.edit)
            refreshContrastSoon()
        case .display(let key):
            var appearance = settings
            appearance.set(preset.style, for: key, name: displays().first { $0.key == key }?.name)
            save(appearance)
            refreshStaleItemFramesIfNeeded(forceLiveRead: appearance.layoutMode.usesItemFrames)
            rebuild(.edit)
            refreshContrastSoon()
        }
    }

    /// Applies a profile's bundled appearance (`SPEC-FURL-2026-11-18-002` R4).
    public func applyProfileAppearance(_ profileAppearance: ProfileAppearance) {
        var appearance = settings
        let becameSplit = appearance.layoutMode != .splitBar && profileAppearance.layoutMode == .splitBar
        appearance.set(profileAppearance.style, for: nil, name: nil)
        appearance.layoutMode = profileAppearance.layoutMode
        appearance.perDisplay = false
        target = .shared
        save(appearance)
        if becameSplit {
            onSplitBarEnabled?()
        }
        refreshStaleItemFramesIfNeeded(forceLiveRead: profileAppearance.layoutMode.usesItemFrames)
        rebuild(.edit)
        refreshContrastSoon()
    }

    /// Measure the Menu Bar on or off (R5 of slice 14): the contrast is checked again.
    public func setMeasureMenuBar(_ on: Bool) {
        var appearance = settings
        appearance.measureMenuBar = on
        save(appearance)
        screenRecording = screenRecordingGranted()
        measureFailed = false
        forgetBackdrops()
        refreshContrastSoon()
    }

    /// The displays the picker lists: the connected ones in AppKit's order, then the ones with a saved style.
    public var displayChoices: [DisplayChoice] {
        let connected = displays().compactMap { display in
            display.key.map { DisplayChoice(key: $0, name: display.name, connected: true) }
        }
        let keys = Set(connected.map(\.key))
        let saved = settings.displays.filter { !keys.contains($0.display) }.map {
            DisplayChoice(key: $0.display, name: $0.name, connected: false)
        }
        return connected + saved
    }

    /// Checks the edited fill's contrast with the bar's items, with the wallpaper strip of each display the edited style
    /// paints when the fill lets it show, and keeps the worst (R5, R11). Each display's sample is read once and kept
    /// until the pane shows again or the displays, the Space or the options change, so that dragging a slider or a
    /// colour decodes nothing; a check that a newer one replaced writes nothing.
    public func refreshContrast() async {
        let fill = editedStyle.fill
        var backdrops: [Double?] = [nil]
        var measureMissed = false
        if Self.showsBackdrop(fill, opaqueMaterials: options.opaqueMaterials), let wallpaper {
            let targets = contrastDisplays()
            if !targets.isEmpty {
                backdrops = []
            }
            for display in targets {
                if settings.style(for: display.key).blackoutNotch, MenuBarGeometry.notchSpan(of: display) != nil {
                    backdrops.append(0.0)
                    continue
                }
                let id = Self.id(of: display)
                if let kept = backdropSamples[id] {
                    backdrops.append(kept)
                    continue
                }
                let request = WallpaperRequest(
                    display: display.key, displayWidth: display.frame.width, displayHeight: display.frame.height,
                    barHeight: MenuBarGeometry.barHeight(of: display))
                let generation = backdropGeneration
                let luminance: Double?
                let granted = screenRecordingGranted()
                if granted != screenRecording {
                    screenRecording = granted
                }
                if settings.measureMenuBar, granted, let measureBar, let main = displays().first {
                    // STYLE-16 (R5 of slice 14): the bar itself, without NookBar's windows, in the coordinates of events.
                    let bar = StyleGeometry.barRect(on: display, menuBarWindow: nil)
                    let strip = StyleGeometry.listBounds(
                        of: DisplayMetrics(frame: bar, visibleFrame: bar), main: main)
                    luminance = await measureBar(strip)
                    let screens = displays()
                    onEvent?(
                        .measured(
                            display: (screens.firstIndex { Self.id(of: $0) == id } ?? 0) + 1, of: screens.count,
                            known: luminance != nil))
                    measureMissed = measureMissed || luminance == nil
                    if measureFailed != measureMissed {
                        measureFailed = measureMissed
                    }
                } else {
                    luminance = await wallpaper.sample(request).luminance
                }
                // Kept even when a newer check replaced this one, so that its read is not lost; a read that began
                // before the wallpaper could have changed is not kept.
                if generation == backdropGeneration {
                    backdropSamples[id] = .some(luminance)
                }
                guard !Task.isCancelled else { return }
                backdrops.append(luminance)
            }
        }
        guard !Task.isCancelled else { return }
        let foregroundIsWhite = darkBar()
        let states = backdrops.map {
            StyleContrast.check(
                fill: editedStyle.fill, foregroundIsWhite: foregroundIsWhite, backdrop: $0,
                opaqueMaterials: options.opaqueMaterials)
        }
        contrast = Self.worst(states)
    }

    /// The displays whose wallpaper the edited style is checked against: the edited display, or for the shared style
    /// each display it paints, the main one when none does.
    private func contrastDisplays() -> [DisplayMetrics] {
        let screens = displays()
        switch target {
        case .display(let key):
            return [screens.first { $0.key == key } ?? screens.first].compactMap { $0 }
        case .shared:
            let painted = screens.filter { display in
                StyleGeometry.paints(on: display)
                    && !(settings.perDisplay && display.key.map { settings.ownStyle(for: $0) != nil } == true)
            }
            return painted.isEmpty ? Array(screens.prefix(1)) : painted
        }
    }

    /// Drops the wallpaper samples, which the next contrast check reads again.
    private func forgetBackdrops() {
        backdropSamples.removeAll()
        backdropGeneration += 1
    }

    /// The lowest ratio of `states`, or unknown when none is known.
    static func worst(_ states: [ContrastState]) -> ContrastState {
        let ratios = states.compactMap { state -> Double? in
            if case .ratio(let ratio) = state { ratio } else { nil }
        }
        return ratios.min().map { .ratio($0) } ?? .unknown
    }

    /// Quitting (R7.c): every overlay closes, with the count of looks drawn after the launch and of fades.
    public func stop() {
        pendingLook?.cancel()
        pendingCheck?.cancel()
        pendingContrast?.cancel()
        pendingPillRead?.cancel()
        let count = overlays.count
        for overlay in overlays.values {
            overlay.host.close()
        }
        overlays = [:]
        onEvent?(.closed(count, appliedAfterLaunch: appliedAfterLaunch, transitions: transitions))
    }

    /// Whether a fade runs on some overlay, and with it a display link (R6.a).
    public var isTransitioning: Bool {
        overlays.values.contains { $0.host.isTransitioning }
    }

    /// The overlays on screen now, for `make measure`'s fade (R6.b).
    public var overlayHosts: [any StyleOverlayHosting] {
        overlays.values.sorted { $0.index < $1.index }.map(\.host)
    }

    /// Copy Diagnostics' line (R7.f).
    public var diagnostics: StyleDiagnostics {
        let screens = displays()
        return StyleDiagnostics(
            on: settings.isOn(displays: screens), fill: settings.shared.fill.kind, perDisplay: settings.perDisplay,
            overlays: overlays.count, displays: screens.count,
            hidden: overlays.values.count { !$0.host.isShown })
    }

    /// Whether the wallpaper behind the bar shows through `fill`, so that the contrast check needs it.
    static func showsBackdrop(_ fill: StyleFill, opaqueMaterials: Bool) -> Bool {
        switch fill {
        case .none: true
        case .solid(let color): color.alpha < 1
        case .gradient(let left, let right): left.alpha < 1 || right.alpha < 1
        case .material, .glass: !opaqueMaterials
        }
    }

    /// Reads the window list `orderSettle` after the overlays were ordered in, and again while one is not listed yet, at
    /// most `orderReads` times (R2).
    private func checkOrderSoon() {
        pendingCheck?.cancel()
        let sleep = sleep
        pendingCheck = Task { @MainActor [weak self] in
            for read in 1...Self.orderReads {
                do {
                    try await pause(sleep, for: Self.orderSettle)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self else { return }
                if self.checkOrder(last: read == Self.orderReads) {
                    return
                }
            }
        }
    }

    /// Checks that each overlay on screen sits behind its display's menu bar (R2): one behind paints, one in front is
    /// hidden at once and logged once a session, and one the window list does not show yet waits for the next read, or
    /// on the `last` one is hidden and logged once a session. True once no overlay waits.
    private func checkOrder(last: Bool) -> Bool {
        let screens = displays()
        guard let main = screens.first else { return true }
        // An unreadable list hides every overlay at once, as a rebuild does (R9.d, INV3).
        guard let list = windows.menuLevelWindows() else {
            for overlay in overlays.values {
                overlay.host.hide()
            }
            if !unreadableLogged, !overlays.isEmpty {
                unreadableLogged = true
                onEvent?(.windowListUnreadable)
            }
            return true
        }
        var behind = 0
        var checked = 0
        var waiting = false
        for (id, overlay) in overlays.sorted(by: { $0.value.index < $1.value.index })
        where overlay.host.isShown && overlay.index < screens.count {
            let bounds = StyleGeometry.listBounds(of: screens[overlay.index], main: main)
            switch MenuBarPresence.isBehindMenuBar(window: overlay.host.windowNumber, display: bounds, in: list) {
            case true?:
                checked += 1
                behind += 1
                covered.remove(id)
                overlay.host.reveal()
            case false?:
                checked += 1
                overlay.host.hide()
                covered.insert(id)
                if coveredLogged.insert(id).inserted {
                    onEvent?(.covered(display: overlay.index + 1, of: screens.count))
                }
            case nil where last:
                checked += 1
                overlay.host.hide()
                if notListedLogged.insert(id).inserted {
                    onEvent?(.notListed(display: overlay.index + 1, of: screens.count))
                }
            case nil:
                waiting = true
            }
        }
        coveredDisplays = covered.compactMap { overlays[$0].map { $0.index + 1 } }.sorted()
        guard !waiting else { return false }
        if checked > 0, lastOrder.map({ $0 != (behind, checked) }) ?? true {
            lastOrder = (behind, checked)
            onEvent?(.order(behind: behind, of: checked))
        }
        return true
    }

    private func count(fade: Bool) {
        guard started else { return }
        appliedAfterLaunch += 1
        if fade {
            transitions += 1
        }
    }

    private func forget(_ id: String) {
        covered.remove(id)
        barHidden[id] = nil
        barWindows[id] = nil
        coveredDisplays = covered.compactMap { overlays[$0].map { $0.index + 1 } }.sorted()
    }

    private func save(_ appearance: StyleSettings) {
        settings = appearance
        var updated = store.settings
        updated.appearance = appearance
        if updated != store.settings {
            store.update(updated)
        }
        onStyleChanged?()
    }

    private func refreshContrastSoon() {
        pendingContrast?.cancel()
        pendingContrast = Task { @MainActor [weak self] in
            await self?.refreshContrast()
        }
    }

    /// An overlay's key: its display's UUID, or its frame for a display without one.
    private static func id(of display: DisplayMetrics) -> String {
        display.key?.uuid
            ?? "frame \(display.frame.x) \(display.frame.y) \(display.frame.width) \(display.frame.height)"
    }
}
