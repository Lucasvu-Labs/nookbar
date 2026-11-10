import Foundation
import NookBarCore

@testable import NookBarUI

/// The displays of this Mac as slice 10 measured them: the 2560 × 1440 pt main display and the built-in one right of it.
enum StyleFixture {
    static let externalKey = key("37D8832A-2D66-4A47-9B5A-7F0C2B5E8E01")
    static let builtInKey = key("39EC9B15-6C3B-4F8E-A2D4-1B9E0C7D5A22")

    /// A made-up display UUID's key.
    static func key(_ uuid: String) -> DisplayKey {
        guard let key = DisplayKey(uuid: uuid) else { preconditionFailure("not a display UUID: \(uuid)") }
        return key
    }
    static let external = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410), key: externalKey, name: "Studio Display")
    static let builtIn = DisplayMetrics(
        frame: ScreenRect(x: 2560, y: 95, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 2560, y: 95, width: 1512, height: 950), safeAreaTop: 32,
        auxiliaryTopLeftArea: ScreenRect(x: 2560, y: 1045, width: 663.5, height: 32),
        auxiliaryTopRightArea: ScreenRect(x: 3408.5, y: 1045, width: 663.5, height: 32), key: builtInKey,
        name: "Built-in Retina Display")
    /// Their menu bar windows, in the window list's coordinates: 30 pt and 33 pt (finding 2).
    static let externalBar = ScreenRect(x: 0, y: 0, width: 2560, height: 30)
    static let builtInBar = ScreenRect(x: 2560, y: 363, width: 1512, height: 33)

    static let solid = MenuBarStyle(fill: .solid(StyleColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 0.6)))

    static func settings(_ style: MenuBarStyle = solid) -> NookBarSettings {
        var settings = NookBarSettings.defaults
        settings.appearance.shared = style
        return settings
    }
}

/// One display's overlay, recorded instead of drawn.
@MainActor
final class FakeOverlay: StyleOverlayHosting {
    let windowNumber: Int
    let display: DisplayMetrics
    let level: Int
    var overlayFrame = ScreenRect(x: 0, y: 0, width: 0, height: 0)
    var isShown = false
    /// Whether the overlay paints: only once a check found it behind its menu bar (R2, INV3).
    private(set) var isRevealed = false
    var isTransitioning = false
    private(set) var looks: [(look: OverlayLook, animated: Bool)] = []
    private(set) var closed = false
    private(set) var shows = 0

    init(windowNumber: Int, display: DisplayMetrics, level: Int) {
        self.windowNumber = windowNumber
        self.display = display
        self.level = level
    }

    func place(_ frame: ScreenRect) {
        overlayFrame = frame
    }

    func apply(_ look: OverlayLook, animated: Bool) {
        looks.append((look, animated))
    }

    func show() {
        isShown = true
        isRevealed = false
        shows += 1
    }

    func reveal() {
        isRevealed = true
    }

    func hide() {
        isShown = false
        isRevealed = false
    }

    func close() {
        closed = true
        isShown = false
        isRevealed = false
    }
}

/// The window list at the menu level: the Window Server's menu bars, and the overlays on screen behind them, or in
/// front of them as a test says.
@MainActor
final class FakeMenuLevelWindows: MenuLevelWindowReading {
    var menuLevel = 24
    var readable = true
    var bars = [StyleFixture.externalBar, StyleFixture.builtInBar]
    /// The overlays the list may show, by the test's rig.
    var overlays: () -> [FakeOverlay] = { [] }
    /// Overlays the list shows in front of every menu bar.
    var inFront: Set<Int> = []
    /// Overlays on screen that the list does not show yet, for as many reads as given (`Int.max` for ever).
    var unlisted: [Int: Int] = [:]
    private(set) var reads = 0

    func menuLevelWindows() -> [MenuLevelWindow]? {
        reads += 1
        guard readable else { return nil }
        let late = Set(unlisted.keys)
        for (window, count) in unlisted where count != Int.max {
            unlisted[window] = count > 1 ? count - 1 : nil
        }
        let shown = overlays().filter { $0.isShown && !$0.closed && !late.contains($0.windowNumber) }
        func listed(_ overlay: FakeOverlay) -> MenuLevelWindow {
            MenuLevelWindow(owner: .this(window: overlay.windowNumber), bounds: overlay.overlayFrame)
        }
        return shown.filter { inFront.contains($0.windowNumber) }.map(listed)
            + bars.map { MenuLevelWindow(owner: .windowServer, bounds: $0) }
            + shown.filter { !inFront.contains($0.windowNumber) }.map(listed)
    }
}

/// The wallpaper strip's luminance per display, as a test sets it; unknown by default.
nonisolated final class FakeWallpaper: WallpaperSampling, @unchecked Sendable {
    var samples: [DisplayKey?: WallpaperSample] = [:]
    private(set) var requests: [WallpaperRequest] = []

    func sample(_ request: WallpaperRequest) async -> WallpaperSample {
        requests.append(request)
        return samples[request.display] ?? .unknown(.noImage)
    }
}

/// The bar's measured luminance, as a test sets it, and the strips measured (R5 of slice 14).
@MainActor
final class FakeBarMeasure {
    var luminance: Double?
    private(set) var strips: [ScreenRect] = []

    init(_ luminance: Double?) {
        self.luminance = luminance
    }

    func measure(_ strip: ScreenRect) -> Double? {
        strips.append(strip)
        return luminance
    }
}

/// A style controller over fakes, with every event it logs.
@MainActor
final class StyleRig {
    let store: FakeSettingsStore
    let windows = FakeMenuLevelWindows()
    let wallpaper = FakeWallpaper()
    var displays = [StyleFixture.external, StyleFixture.builtIn]
    var overlays: [FakeOverlay] = []
    var darkBar = true
    var options = AccessibilityOptions()
    var events: [StyleEvent] = []
    let sleeps = SleepLog()
    private var nextWindow = 40

    init(_ settings: NookBarSettings = StyleFixture.settings()) {
        store = FakeSettingsStore(settings)
        windows.overlays = { [unowned self] in overlays }
    }

    lazy var controller: StyleController = {
        let controller = StyleController(
            store: store, windows: windows, displays: { [unowned self] in displays },
            makeOverlay: { [unowned self] display, level in
                nextWindow += 1
                let overlay = FakeOverlay(windowNumber: nextWindow, display: display, level: level)
                overlays.append(overlay)
                return overlay
            },
            darkBar: { [unowned self] in darkBar }, options: { [unowned self] in options }, wallpaper: wallpaper,
            sleep: { [sleeps] in sleeps.add($0) })
        controller.onEvent = { [unowned self] in events.append($0) }
        return controller
    }()

    /// The overlays not closed, the main display's first.
    var open: [FakeOverlay] {
        overlays.filter { !$0.closed }
    }
}

/// The waits a controller asked for; each returns at once.
nonisolated final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Duration] = []

    func add(_ duration: Duration) {
        lock.withLock { all.append(duration) }
    }

    var durations: [Duration] {
        lock.withLock { all }
    }
}
