import CoreGraphics
import Foundation

// The ports FurlPlatform and FurlStorage implement and FurlUI uses. Positions are global Quartz coordinates:
// origin at the top left of the main display, y down.

// MARK: - The menu bar

/// Reads other apps' status items from the window server and names them through Accessibility.
public protocol MenuBarReading: Sendable {
    /// Every other app's status item, left to right, including the ones pushed out of view, and Furl's own items.
    /// `appKitControls` are the positions AppKit reports for Furl's items; since macOS 26 Control Center shows the
    /// items and AppKit's positions are placeholders, so the scan finds them itself where it can.
    func scan(appKitControls: [ControlItem: CGRect]) async -> MenuBarScan
    /// Where one item's window is now, without naming anything; quick enough to ask repeatedly.
    func frame(ofWindow windowID: UInt32) -> CGRect?
}

/// Why Furl did not move an item.
public enum MoveError: Error, Equatable, Sendable {
    /// Posting mouse events needs Accessibility access.
    case noAccessibility
    /// Mission Control, Spotlight, a zoomed screen or a Space switch would catch the drag.
    case blocked(String)
    case itemNotFound
    /// The item did not end up where it was dropped.
    case notMoved
}

/// Moves items the way a person does: by dragging them with ⌘ held down.
public protocol ItemMoving: Sendable {
    /// Drags the item's centre to `point` and lets go there.
    func drag(_ item: MenuBarItem, to point: CGPoint) async throws
    /// Lets go of a drag still in progress, for quitting in the middle of one.
    func releaseDrag()
}

/// Clicks another app's item for the user and follows the menu it opens (BAR-03).
public protocol ItemClicking: Sendable {
    func click(at point: CGPoint, rightButton: Bool) async throws
    /// Returns when the app that owns the item closes its menu, or after `timeout` for apps that never say so.
    func waitForMenuToClose(ownerPID: Int32, timeout: Duration) async
}

/// Pictures of items for the secondary bar and Quick Search, and the grey thumbnails behind icon-change rules.
public protocol IconCapturing: Sendable {
    /// PNG images by item ID; items that cannot be captured, for example without Screen Recording, are missing.
    func images(of items: [MenuBarItem]) async -> [String: Data]
    /// 64 grey values, row by row, or `nil` when the item cannot be captured.
    func luminance(of item: MenuBarItem) async -> [UInt8]?
}

/// What else is happening around the status items.
public protocol MenuBarSurroundings: Sendable {
    /// Global x where the frontmost app's menus end, read through Accessibility; `nil` without access.
    func appMenuRightEdge() async -> CGFloat?
    /// Whether a menu or a popover opened from the menu bar is showing now.
    func isMenuOpen() -> Bool
}

/// The pointer near the menu bar (HIDE-03). Furl's own synthetic events never arrive here.
public enum PointerEvent: Equatable, Sendable {
    case moved(CGPoint)
    case clicked(CGPoint)
    case scrolled(CGPoint, deltaY: Double)
}

@MainActor
public protocol PointerMonitoring: AnyObject {
    func start(_ handler: @escaping @MainActor (PointerEvent) -> Void)
    func stop()
}

// MARK: - Shortcuts, rules and system settings

@MainActor
public protocol HotKeyRegistering: AnyObject {
    /// `false` when the shortcut cannot be registered, usually because another app holds it.
    func register(_ hotKey: HotKey, id: UInt32, action: @escaping @MainActor () -> Void) -> Bool
    func unregisterAll()
}

/// App, power, Wi-Fi and Bluetooth changes for rules; each source tells only about changes (RULE-01).
@MainActor
public protocol RuleEventSource: AnyObject {
    /// Starts listening; the first events describe the current power and Wi-Fi state. Bluetooth is watched only
    /// when a rule needs it, because macOS asks the user for access the first time.
    func start(watchingBluetooth: Bool, _ handler: @escaping @MainActor (RuleEvent) -> Void)
    func stop()
}

public protocol ScriptRunning: Sendable {
    /// Runs a shell command; `true` when it exits with 0 within `timeout`.
    func run(_ command: String, timeout: Duration) async -> Bool
}

/// Approves the commands of shell-command rules (RULE-07). Settings signs a command when the user saves or approves
/// it, and a rule runs only while that signature holds, so a command another program writes into the rules file
/// does not run with Furl's permissions (ADR-FURL-2026-10-22-005).
public protocol CommandApproving: Sendable {
    /// Signs `command`, making Furl's key the first time; `nil` when the key cannot be made or read.
    func approve(_ command: String) async -> String?
    /// Whether `approval` is Furl's signature over exactly `command`. It never makes a key.
    func isApproved(_ command: String, approval: String?) async -> Bool
}

/// The system-wide spacing between status items (BAR-08). `nil` means the macOS default.
public protocol SpacingPreferences: Sendable {
    func current() -> (spacing: Int?, padding: Int?)
    func apply(spacing: Int?, padding: Int?) throws
}

public enum Permission: String, CaseIterable, Sendable {
    /// Names, moves and clicks other apps' items.
    case accessibility
    /// Pictures of hidden items and icon-change rules.
    case screenRecording
    /// Wi-Fi network names for rules.
    case location
    /// Bluetooth devices for rules.
    case bluetooth
}

public enum PermissionState: Equatable, Sendable {
    case granted
    case denied
    case notDetermined
}

public protocol PermissionChecking: Sendable {
    func state(of permission: Permission) -> PermissionState
    /// Shows the system's prompt where there is one.
    func request(_ permission: Permission)
    func openSettings(for permission: Permission)
}

public protocol LoginItemManaging: Sendable {
    func isEnabled() -> Bool
    func setEnabled(_ enabled: Bool) throws
}

// MARK: - Language

/// The interface language the user picked in Settings, kept where macOS reads it when Furl starts
/// (ADR-WS-2026-10-22-004).
public protocol InterfaceLanguageStoring: Sendable {
    /// The languages Furl ships, as codes such as "en" and "vi".
    var available: [String] { get }
    /// The language the user picked, or `nil` when Furl follows macOS.
    func chosen() -> String?
    /// The shipped language macOS picks for Furl when the user picked none, from the languages of the whole Mac.
    var systemLanguage: String? { get }
    /// Saves the choice for the next start; `nil` follows macOS again.
    func choose(_ language: String?)
}

/// Quits Furl and opens it again, so a new language reaches all of it, the menus and permission prompts too.
public protocol AppRelaunching: Sendable {
    /// Arranges for Furl to open again once it has quit, then quits. When that cannot be arranged it throws and
    /// Furl keeps running.
    @MainActor func relaunch() throws
}

// MARK: - Storage

/// Settings, profiles, rules, Furl's own items and the rule log.
public protocol FurlStoring: Sendable {
    func loadSettings() -> FurlSettings
    func saveSettings(_ settings: FurlSettings) throws
    func loadProfiles() -> [Profile]
    func saveProfiles(_ profiles: [Profile]) throws
    func loadRules() -> [Rule]
    func saveRules(_ rules: [Rule]) throws
    func loadLayout() -> BarLayout
    func saveLayout(_ layout: BarLayout) throws
    func ruleLog() -> [RuleLogEntry]
    func appendRuleLog(_ entry: RuleLogEntry) throws
    func clearRuleLog() throws
}

/// Tells whether the last session ended without saying goodbye, so a crash never leaves items out of view.
public protocol SessionRecording: Sendable {
    /// Whether the previous session crashed; marks this one as running.
    func begin() -> Bool
    /// Marks this session as ended normally.
    func end()
}

/// Conceals and reveals status items by bundle identifier when the operating system hosts status items in a shared
/// `MenuBarAgent` bar window instead of letting wide dividers push items off-screen (macOS 27+).
@MainActor
public protocol StatusItemConcealing: AnyObject {
    var isAvailable: Bool { get }
    var concealedBundleIDs: Set<String> { get }
    func apply(concealed: Set<String>, knownBundles: Set<String>)
    func invalidate()
}

/// Default no-op concealer used on macOS 14–26 and in tests that exercise divider expansion.
@MainActor
public final class NoOpStatusItemConcealer: StatusItemConcealing {
    public init() {}
    public var isAvailable: Bool { false }
    public var concealedBundleIDs: Set<String> { [] }
    public func apply(concealed: Set<String>, knownBundles: Set<String>) {}
    public func invalidate() {}
}
