import Foundation

/// NookBar's own `AppleLanguages` preference: the key in its own defaults domain, never the global one.
public protocol LanguagePreferenceStoring: AnyObject {
    var appleLanguages: [String]? { get set }
}

/// Restarts NookBar so that a new interface language takes effect.
@MainActor
public protocol AppRestarting {
    func restart()
}

/// The NookBarScanner service: its version, and the reading of the menu bar it makes for NookBar (SCAN-01, SCAN-02).
public protocol ScannerConnecting: Sendable {
    func version() async throws -> String
    /// Reads the extras menu bars of `targets` in NookBarScanner; fails when the service does not answer within 1 s,
    /// or breaks off.
    func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan
    /// The right edge of the menus of the app with `processIdentifier`, in the coordinates of events, as NookBarScanner
    /// reads them (HIDE-06, R8); nil when the app shows no menu or NookBarScanner is not trusted. It fails when the
    /// service does not answer within 300 ms.
    func menusEnd(of processIdentifier: Int32) async throws -> Double?
    /// Presses one item of the app with `processIdentifier` through NookBarScanner (BAR-15, R1 of slice 14); it fails
    /// when the service does not answer within 2.5 s.
    func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?
    ) async throws -> PressOutcome
}

extension ScannerConnecting {
    /// No menus are known: a scanner that cannot read them leaves every zone to open as before (R8's exception).
    public func menusEnd(of processIdentifier: Int32) async throws -> Double? {
        nil
    }

    /// A scanner that cannot press finds nothing to press: the click shows no room, as before slice 14.
    public func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?
    ) async throws -> PressOutcome {
        .notFound
    }
}

/// The running apps NookBar asks NookBarScanner to read: regular and accessory apps, NookBar included (SCAN-04).
@MainActor
public protocol RunningAppsListing {
    func scanTargets() -> [ScanTarget]
    /// The bundle identifiers of the apps the last look at the running apps found to read, for whether an item's app
    /// still runs as Quick Search or the secondary bar opens. A listing that keeps them, as `RunningApps` does, looks at
    /// no app when it is read (SEARCH-08, SPEC-FURL-2026-11-21-005).
    var targetBundles: Set<String> { get }
}

extension RunningAppsListing {
    /// A new look, for a listing that keeps none.
    public var targetBundles: Set<String> {
        Set(scanTargets().compactMap(\.bundleIdentifier))
    }
}

/// Whether the main display's menu bar is on screen: a full-screen video takes it off while Accessibility keeps
/// listing the items (HIDE-19, finding 10); and whether a menu is open, which keeps a zone from collapsing on its own
/// (HIDE-04).
@MainActor
public protocol MenuBarWindowChecking {
    var mainMenuBarOnScreen: Bool { get }
    /// Whether a window is on screen at the pop-up menu level, as every open menu is (S0, G4).
    var isMenuOpen: Bool { get }
}

/// Pictures of parts of the menu bar without NookBar's own windows (RULE-08, STYLE-16; slice 14), taken only while
/// Screen Recording is granted: an item's frame as 64 grey levels, and a bar strip's mean luminance.
public protocol MenuBarCapturing: Sendable {
    func grays(of frame: ScreenRect) async -> [UInt8]?
    func luminance(of strip: ScreenRect) async -> Double?
}

/// The two spacing keys every app's status items use (BAR-08, BAR-09; ADR-FURL-2026-11-03-005): read at any time,
/// written or deleted only when the user presses Apply Spacing or Restore Apple's Spacing, through one adapter.
public protocol SystemSpacingStoring: Sendable {
    func current() -> SpacingReading
    func apply(_ spacing: SystemSpacing) throws
    func restore() throws
}

/// The windows at the menu bar's level (R2, R9 of slice 11), as the window list gives them with no permission: who owns
/// each, its bounds and, for NookBar's own, its number; never a name.
@MainActor
public protocol MenuLevelWindowReading {
    /// The menu bar's window level, read at run time: 24 on macOS 27.2 (STYLE-01).
    var menuLevel: Int { get }
    /// The windows on screen at `menuLevel`, front to back, or nil when the window list cannot be read. On macOS 26
    /// alone the status-item windows of Control Center and SystemUIServer one level above come too, as `.statusBarItem`
    /// (ADR-FURL-2026-11-26-006).
    func menuLevelWindows() -> [MenuLevelWindow]?
}

/// The wallpaper strip behind a display's menu bar, read from the desktop picture's file (STYLE-15, R11 of slice 11).
public protocol WallpaperSampling: Sendable {
    func sample(_ request: WallpaperRequest) async -> WallpaperSample
}

/// NookBar's settings as `settings.json` keeps them (DATA-01, DATA-02, SETT-03).
@MainActor
public protocol SettingsStoring: AnyObject {
    /// The settings read at launch, with defaults where the file had none, and every change since.
    var settings: NookBarSettings { get }
    /// Takes a change. It is saved once 300 ms pass without another one, and never when nothing changed.
    func update(_ settings: NookBarSettings)
    /// Saves a change that is still waiting, as NookBar quits.
    func flush()
}

/// Puts text on the pasteboard, as Copy Diagnostics does (DIAG-01).
@MainActor
public protocol TextCopying {
    func copy(_ text: String)
}

/// NookBar's data folder in Finder (DIAG-02).
@MainActor
public protocol DataFolderShowing {
    /// Creates the folder with mode 0700 when it is missing, then opens it in Finder.
    func open() throws
    /// The file name of the newest set-aside copy of a data file, if there is one.
    var newestSetAside: String? { get }
    /// Selects the newest set-aside copy in Finder.
    func revealNewestSetAside()
}

/// NookBar's own log entries (DIAG-06).
public protocol LogExporting: Sendable {
    /// Writes NookBar's entries of the last hour to `url`, private values redacted as the log redacts them, and returns
    /// how many it wrote.
    func exportLastHour(to url: URL) throws -> Int
}

/// Reads whether macOS grants a permission, with checks that never show a prompt (PERM-02, ADR-FURL-2026-11-16-001).
@MainActor
public protocol PermissionChecking {
    func isGranted(_ permission: Permission) -> Bool
    /// macOS's answer for `permission`: Location and Bluetooth also say whether the user was asked and whether a
    /// configuration profile restricts them (PERM-02, R7 of slice 9).
    func authorization(_ permission: Permission) -> PermissionAuthorization
}

extension PermissionChecking {
    public func authorization(_ permission: Permission) -> PermissionAuthorization {
        isGranted(permission) ? .granted : .notGranted
    }
}

/// Asks macOS for a permission (PERM-01, ADR-FURL-2026-11-16-001): the only call that may show macOS's prompt, which
/// NookBar makes only when the user presses Allow….
@MainActor
public protocol PermissionRequesting {
    /// Asks macOS for `permission`, and returns whether it is granted now; macOS answers the prompt later.
    @discardableResult
    func request(_ permission: Permission) -> Bool
}

/// System Settings at a permission's pane (PERM-09).
@MainActor
public protocol SystemSettingsOpening {
    /// Opens Privacy & Security at `permission`'s pane, or at its top when that pane's link does not open.
    func openPane(for permission: Permission)
    /// Opens System Settings at Focus (RULE-13); false when nothing opened it.
    func openFocus() -> Bool
    /// Opens Privacy & Security at Automation, where the user allows NookBar to control an app (RULE-14).
    func openAutomationPane()
}

/// System Settings as NookBar's permission helper needs it (PERM-11): read from the running apps and the window list's
/// owners, levels and bounds, never a window's name or picture (INV3 of SPEC-FURL-2026-11-16-001).
@MainActor
public protocol SystemSettingsLocating {
    func systemSettingsPresence() -> SystemSettingsPresence
}

extension SystemSettingsOpening {
    public func openFocus() -> Bool {
        false
    }

    public func openAutomationPane() {}
}

/// macOS's answer for sending Apple events to one app (PERM-07, RULE-14, ADR-FURL-2026-11-10-004), which only
/// `SystemPermissions.swift` reads and asks. Both calls block: callers on the main actor read through a `@concurrent`
/// function, and wait for the request, which lasts until the user answers macOS's prompt, on a Dispatch thread.
public protocol AutomationPermitting: Sendable {
    /// macOS's answer for the app with `bundleIdentifier`, read without a prompt.
    func automation(of bundleIdentifier: String) -> AutomationState
    /// Asks macOS, which shows its prompt when it has not asked yet and answers once the user has: NookBar calls it only
    /// when the user presses Allow… on a rule (ADR-FURL-2026-11-16-001).
    func requestAutomation(of bundleIdentifier: String) -> AutomationState
}

/// NookBar as a login item, which opens it when the user logs in (LOGIN-01, LOGIN-02).
@MainActor
public protocol LoginItemManaging {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    /// Login Items in System Settings, where the user approves a login item.
    func openSystemSettings()
}

/// How a drag moves (S0, G2, ADR-FURL-2026-11-25-002): `quick` (120 ms after 30 ms settle), `snappy` for pass 1
/// (25 ms settle, 180 ms ⌘ hold, 16 moves in 160 ms, 80 ms target dwell, 25 ms post-up = 470 ms), or `held` like a
/// hand (30 ms settle, 300 ms ⌘ hold, 20 moves in 500 ms, 100 ms target dwell, 30 ms post-up = 960 ms).
public enum DragPace: String, Sendable {
    case quick
    case snappy
    case held
}

/// Why a drag stopped.
public enum DragError: Error, Equatable, Sendable {
    /// The pointer moved, or a button went down, before NookBar pressed its own: someone uses the mouse.
    case mouseInUse
    /// A Space change, an error or quit released the drag under way (HIDE-25).
    case interrupted
    /// macOS made no event.
    case unavailable
}

/// How a Debug or measure build treats NookBar's drags (R7): it records them and posts nothing, unless it was started
/// with `-NookBarDrags post`, which only the owner passes while watching (`make run DRAGS=post`). The shipped Release
/// build reads no such argument and posts.
public enum DragMode: Equatable, Sendable {
    case record
    case post

    /// The mode for the value of `-NookBarDrags`.
    public init(argument: String?) {
        self = argument == "post" ? .post : .record
    }
}

/// Posts NookBar's ⌘-drags of other apps' status items (HIDE-01, HIDE-25, HIDE-29): left mouse events only, each
/// tagged with `SyntheticEvent.tag`, in the coordinates of events (from the main display's top left corner).
public protocol ItemDragging: Sendable {
    /// Whether macOS lets NookBar post events, as Accessibility allows it; a check that never prompts.
    var canPost: Bool { get }
    /// One ⌘-drag from `start` to `end`, the pointer put back where it was; throws `DragError`.
    func drag(from start: ScreenPoint, to end: ScreenPoint, pace: DragPace) async throws
    /// Releases a drag under way at its start point, with ⌘, and puts the pointer back, once; nothing when no drag is
    /// held (HIDE-25, HIDE-34).
    func releaseHeld()
}

/// What may keep NookBar from dragging now (HIDE-24).
@MainActor
public protocol DragConditionsReading: AnyObject {
    func conditions() -> DragConditions
    /// Whether Mission Control covers a display now, as `DragSafety.missionControlOpen` reads the window list: a reading
    /// of the menu bar taken meanwhile holds none of NookBar's items (SPEC-FURL-2026-11-18-006).
    var missionControlOpen: Bool { get }
    /// Whether the main display's menu bar window is on screen now, as `MenuBarWindowChecking` reads it: a full-screen
    /// app's Space hides it, and a reading of the menu bar taken meanwhile holds none of NookBar's items
    /// (SPEC-FURL-2026-11-21-006).
    var mainMenuBarOnScreen: Bool { get }
    /// Called when the active Space changes, as during a drag.
    var onSpaceChange: (() -> Void)? { get set }
}

/// The saved layout in `profiles.json` (HIDE-19, PROF-01).
@MainActor
public protocol LayoutStoring: AnyObject {
    /// The profiles read at launch and saved since; nil while there are none.
    var profiles: ProfileSet? { get }
    /// Writes `profiles` at once when it differs from what the file holds.
    func save(_ profiles: ProfileSet)
}

/// Posts NookBar's delegated clicks on other apps' status items (BAR-03, HIDE-29, R3, ADR-FURL-2026-11-19-002): one
/// mouse down and up of a button, tagged with `SyntheticEvent.tag`, with no modifier flags, in the coordinates of events.
/// `EventDragger` is its adapter, as for the drags.
public protocol ItemClicking: Sendable {
    /// Whether macOS lets NookBar post events, as Accessibility allows it; a check that never prompts.
    var canPost: Bool { get }
    /// One click of `button` at `point`, the pointer put back where it was; throws `DragError`.
    func click(at point: ScreenPoint, button: ClickButton) async throws
}

/// A picture of one item, cut from a capture of the menu bar at the display's pixel scale (BAR-02, R2): kept in memory
/// only, never written, logged or copied (INV3).
public struct ItemPicture: Equatable, Sendable {
    public var png: Data
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Point width of the item frame in the menu bar when captured, used to preserve wide telemetry proportions.
    public var pointWidth: Double?
    /// Backing pixel scale (`pixel / point`) captured from the display when known.
    public var pointScale: Double?
    /// Whether the capture came from a transparent isolated layer rather than an opaque desktop composite.
    public var hasTransparentBackground: Bool
    /// Whether visible glyph pixels in a transparent capture are light (`true`), dark (`false`), or unknown (`nil`).
    public var glyphsAreLight: Bool?

    public init(
        png: Data, pixelWidth: Int, pixelHeight: Int, pointWidth: Double? = nil, pointScale: Double? = nil,
        hasTransparentBackground: Bool = false, glyphsAreLight: Bool? = nil
    ) {
        self.png = png
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointScale = pointScale
        self.hasTransparentBackground = hasTransparentBackground
        self.glyphsAreLight = glyphsAreLight
    }

    /// Whether a contrasting backing is required behind a transparent item picture for `darkAppearance`.
    public func needsContrastingBacking(darkAppearance: Bool) -> Bool {
        guard hasTransparentBackground, let glyphsAreLight else { return false }
        return glyphsAreLight != darkAppearance
    }
}

/// Frames to capture in one menu bar screenshot: named app items and positional system items.
public struct PictureCaptureRequest: Equatable, Sendable {
    public var items: [ItemKey: ScreenRect]
    public var system: [Int: ScreenRect]
    public var menuBar: ScreenRect

    public init(items: [ItemKey: ScreenRect] = [:], system: [Int: ScreenRect] = [:], menuBar: ScreenRect) {
        self.items = items
        self.system = system
        self.menuBar = menuBar
    }
}

/// Pictures cropped from one capture of the menu bar, keeping system items separate from named app items.
public struct PictureCaptureResult: Equatable, Sendable {
    public var items: [ItemKey: ItemPicture]
    public var system: [Int: ItemPicture]

    public init(items: [ItemKey: ItemPicture] = [:], system: [Int: ItemPicture] = [:]) {
        self.items = items
        self.system = system
    }
}

/// Pictures of items from the menu bar (BAR-02, R2): it captures nothing and asks for nothing without Screen Recording.
public protocol ItemPictureCapturing: Sendable {
    /// The pictures of the items at `frames`, in the coordinates of events, cut from one capture of `menuBar`; empty
    /// without Screen Recording or when the capture fails.
    func capture(_ frames: [ItemKey: ScreenRect], menuBar: ScreenRect) async -> [ItemKey: ItemPicture]

    /// Pictures of both named items and positional system items from one capture of `request.menuBar`.
    func capture(_ request: PictureCaptureRequest) async -> PictureCaptureResult
}

extension ItemPictureCapturing {
    public func capture(_ request: PictureCaptureRequest) async -> PictureCaptureResult {
        PictureCaptureResult(items: await capture(request.items, menuBar: request.menuBar))
    }
}

/// NookBar's global shortcuts (SEARCH-01, SEARCH-05, SEARCH-10, PERM-06): Carbon's hotkeys, which need no event tap, no
/// key monitor and no permission prompt (S0, G8). `CarbonHotkeys` is its adapter.
@MainActor
public protocol HotkeyRegistering: AnyObject {
    /// Registers `combo` under `id`, in place of what `id` had; macOS's status, 0 when registered.
    func register(_ combo: KeyCombo, id: UInt32) -> Int32
    func unregister(_ id: UInt32)
    func unregisterAll()
    /// A press: its ID and its event's time stamp, in seconds since the system started; called on the main thread.
    var onPress: ((UInt32, Double) -> Void)? { get set }
    /// The clock of those time stamps.
    var now: Double { get }
    /// The enabled macOS shortcuts, as `CopySymbolicHotKeys` lists them (SEARCH-10).
    func systemShortcuts() -> [KeyCombo]
}

/// The user's spacers, groups and widgets in `layout.json` (BAR-05, BAR-06, BAR-11, R5, R6, R10).
@MainActor
public protocol OwnItemsStoring: AnyObject {
    /// What was read at launch and saved since; empty when the file holds nothing.
    var items: OwnItems { get }
    /// Writes `items` at once when it differs from what the file holds.
    func save(_ items: OwnItems)
}

/// The files the user picks for Export… and Import… of profiles (PROF-04, D4 of slice 8): a read takes at most `limit`
/// bytes and refuses a larger file by its size before reading it; a write replaces the file whole.
public protocol ProfileFileAccessing: Sendable {
    /// The file's bytes; throws `ProfileImportError.tooLarge` for a file of more than `limit` bytes.
    func read(_ url: URL, limit: Int) throws -> Data
    func write(_ data: Data, to url: URL) throws
}

/// The apps rules watch (RULE-02, D6 of slice 9): launches and quits by bundle, from the key-value observing that scans
/// use, and the app in front, from the workspace's activation notification, watched only between `startAppEvents` and
/// `stopAppEvents`.
@MainActor
public protocol AppEventsWatching: AnyObject {
    /// Starts reporting each change on the main thread; returns the app in front now, the source's baseline.
    func startAppEvents(_ handler: @escaping @MainActor (AppEvent) -> Void) -> String?
    func stopAppEvents()
}

/// The internal battery and the power adapter (RULE-03): macOS's power source notification, registered only between
/// `start` and `stop`.
@MainActor
public protocol PowerSourceWatching: AnyObject {
    /// Starts reporting each change on the main thread; returns the reading now, the source's baseline.
    func start(_ handler: @escaping @MainActor (PowerReading) -> Void) -> PowerReading
    func stop()
}

/// The Wi-Fi network's name (RULE-04): started only while Location is granted, since macOS gives no name without it.
@MainActor
public protocol WiFiWatching: AnyObject {
    /// Starts reporting the name after each change on the main thread, nil while no network is joined; returns the
    /// name now, the source's baseline.
    func start(_ handler: @escaping @MainActor (String?) -> Void) -> String?
    func stop()
}

/// Bluetooth devices connecting (RULE-05): started only while Bluetooth is allowed, so that no call raises its prompt.
@MainActor
public protocol BluetoothWatching: AnyObject {
    /// Starts reporting connections and disconnections on the main thread; returns the addresses of the devices
    /// connected now, the source's baseline.
    func start(_ handler: @escaping @MainActor (BluetoothEvent) -> Void) -> Set<String>
    func stop()
}

/// The changes after which the time windows are read again (RULE-06): the Mac woke, or the clock, the time zone or the
/// day changed.
@MainActor
public protocol ClockChangeWatching: AnyObject {
    func start(_ handler: @escaping @MainActor () -> Void)
    func stop()
}

/// Connected displays by UUID (`SPEC-003` R1): started only while an enabled rule needs `.displays`.
@MainActor
public protocol DisplayWatching: AnyObject {
    func start(_ handler: @escaping @MainActor (Set<DisplayKey>) -> Void) -> Set<DisplayKey>
    func stop()
}

/// System dark/light appearance (`SPEC-003` R1): started only while an enabled rule needs `.appearance`.
@MainActor
public protocol AppearanceWatching: AnyObject {
    func start(_ handler: @escaping @MainActor (Bool) -> Void) -> Bool
    func stop()
}

/// Runs approved commands (RULE-12, R5 of slice 9): `zsh -f -c` with a fixed environment, in a process group of
/// its own, ended after 10 s.
public protocol ShellCommandRunning: Sendable {
    func run(_ command: String) async -> ShellOutcome
    /// Runs one AppleScript rule's check of `script` for the app `target` (RULE-14, ADR-FURL-2026-11-10-004):
    /// `ShellLaunch.plan(appleScript:target:account:)`, started, watched and ended as `run` does a command.
    func runAppleScript(_ script: String, target: String) async -> ShellOutcome
    /// Kills every check still running, as NookBar quits.
    func stopAll()
}

/// Why an approval could not be made (RULE-11).
public enum ApprovalError: Error, Equatable, Sendable {
    /// The keychain refused, with its status code.
    case keychain(Int32)
}

/// Approves a rule's text and checks approvals (RULE-11, RULE-14, ADR-FURL-2026-10-22-005, ADR-FURL-2026-11-10-004):
/// HMAC-SHA256 of `ApprovedText.signedMessage` under the key in NookBar's login-keychain item.
public protocol CommandApproving: Sendable {
    /// NookBar's approval of exactly `text`; makes NookBar's key the first time. Throws `ApprovalError`.
    func approve(_ text: ApprovedText) async throws -> Data
    /// Whether `approval` is NookBar's approval of exactly `text`; reads no key for a nil approval and never makes one.
    func verify(_ text: ApprovedText, approval: Data?) async -> Bool
}

extension CommandApproving {
    /// NookBar's approval of exactly the shell command `command`.
    public func approve(_ command: String) async throws -> Data {
        try await approve(.shell(command))
    }

    /// Whether `approval` is NookBar's approval of exactly the shell command `command`.
    public func verify(_ command: String, approval: Data?) async -> Bool {
        await verify(.shell(command), approval: approval)
    }
}

/// `rules.json` (RULE-18).
@MainActor
public protocol RulesStoring: AnyObject {
    /// The rules read at launch and saved since; empty when the file holds none or could not be read.
    var rules: RuleSet { get }
    /// The file name of the copy an unreadable `rules.json` was set aside as at launch.
    var setAsideName: String? { get }
    /// Writes `rules` at once when they differ from what the file holds.
    func save(_ rules: RuleSet)
}

/// `rule-log.json` (RULE-10).
@MainActor
public protocol RuleLogStoring: AnyObject {
    var log: RuleLog { get }
    /// Takes a change; it is written once 300 ms pass without another, and never when nothing changed.
    func update(_ log: RuleLog)
    /// Writes a change that is still waiting, as NookBar quits.
    func flush()
}

/// Trims AppKit's 16 pt outer margin off NookBar's five zone control items while their zone shows (`HIDE-21`,
/// `SPEC-FURL-2026-11-24-005`).
@MainActor
public protocol ControlMarginTrimming: Sendable {
    /// Whether the runtime exposes per-item margin trimming with the expected Objective-C signature.
    var isAvailable: Bool { get }
    /// Sets whether `item` trims AppKit's outer margin (`true`) or keeps AppKit's standard margin (`false`).
    @discardableResult
    func setTrimmed(_ trimmed: Bool, on item: AnyObject) -> Bool
}

/// The public-API fallback (`HIDE-21`): leaves AppKit's 16 pt margin on every status item.
public struct UntrimmedControlMargins: ControlMarginTrimming {
    public init() {}

    public var isAvailable: Bool { false }

    @discardableResult
    public func setTrimmed(_ trimmed: Bool, on item: AnyObject) -> Bool {
        false
    }
}
