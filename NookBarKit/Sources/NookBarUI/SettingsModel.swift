import AppKit
import Foundation
import NookBarCore
import Observation

/// What the Settings window shows and remembers (SETT-01 to SETT-04): its sections, the one selected, its frame, and
/// General's Reset All Settings.
@Observable
public final class SettingsModel {
    /// The sections whose features exist, in SETT-01's order. A section joins when its slice builds it (SETT-01): Secondary
    /// Bar and Widgets with slice 6, where the bar and the user's items exist.
    public let sections: [SettingsSection]
    public private(set) var selection: SettingsSection = .general
    /// The "reset all settings?" question is showing.
    public var isAskingToReset = false
    public let language: LanguageModel
    public let about: AboutModel
    public let permissions: PermissionsModel
    public let loginItem: LoginItemModel
    public let menuBar: MenuBarModel
    /// The zones and the hiding settings; nil where nothing hides, as in some tests.
    public let zones: ZonesController?
    /// The saved layout and the arrangement; nil where nothing arranges, as in some tests.
    public let layout: LayoutController?
    /// The secondary bar; nil where there is none, as in some tests.
    public let secondaryBar: SecondaryBarController?
    /// The user's spacers, groups and widgets; nil where there are none, as in some tests.
    public let ownItems: OwnItemsController?
    /// Settings › Menu Bar's zones, which items drag between (SPEC-FURL-2026-11-09-009).
    public let wells: ZoneWellsModel?
    /// Settings › Shortcuts and the hidden icon (slice 7).
    public let shortcuts: ShortcutsController?
    /// Hover, a click and scrolling in the menu bar's empty stretch (slice 7, HIDE-03).
    public let pointerReveal: PointerRevealController?
    /// Settings › Profiles (slice 8); nil where there are none, as in some tests.
    public let profiles: ProfilesController?
    /// Settings › Rules (slice 9); nil where there are none, as in some tests.
    public let rules: RulesController?
    /// Settings › Appearance (slice 11); nil where there is no style, as in some tests.
    public let style: StyleController?
    /// Settings › Advanced (slice 13): the system spacing, nil where it is not set up.
    public let spacing: SpacingModel?
    /// Settings › Advanced (`SPEC-003` R5): full configuration backup and restore.
    public var backup: BackupModel?
    /// The icon of the app with a bundle identifier, for the zones' chips; the composition root gives it.
    @ObservationIgnored public let appIcon: (String) -> NSImage?
    /// NookBar's menu bar template logo for Settings › Menu Bar's icon preview.
    @ObservationIgnored public let menuBarIcon: NSImage?
    /// Called after a reset, so that the window takes its default size and place again.
    @ObservationIgnored public var onReset: (() -> Void)?
    /// Called once in each opening of the Settings window, when Menu Bar first shows in it, so that NookBar can read the
    /// bar for its wells (R2 of SPEC-FURL-2026-11-19-001). Covering and uncovering the window is the same opening, and
    /// only closing it ends one, so that a bar NookBar cannot read in full never shows its zones each time the window
    /// comes back to view (review F20).
    @ObservationIgnored public var onMenuBarShown: (() -> Void)?
    @ObservationIgnored private var menuBarToldThisOpening = false

    @ObservationIgnored private let store: any SettingsStoring

    @ObservationIgnored private var windowVisible = false

    public init(
        store: any SettingsStoring, language: LanguageModel, about: AboutModel, permissions: PermissionsModel,
        loginItem: LoginItemModel, menuBar: MenuBarModel, zones: ZonesController? = nil,
        layout: LayoutController? = nil, secondaryBar: SecondaryBarController? = nil,
        ownItems: OwnItemsController? = nil, shortcuts: ShortcutsController? = nil,
        pointerReveal: PointerRevealController? = nil, profiles: ProfilesController? = nil,
        rules: RulesController? = nil, style: StyleController? = nil, spacing: SpacingModel? = nil,
        backup: BackupModel? = nil,
        appIcon: @escaping (String) -> NSImage? = { _ in nil },
        menuBarIcon: NSImage? = NSImage(named: "MenuBarIcon")
    ) {
        self.rules = rules
        self.style = style
        self.spacing = spacing
        self.backup = backup
        self.zones = zones
        self.layout = layout
        self.secondaryBar = secondaryBar
        self.ownItems = ownItems
        self.appIcon = appIcon
        self.menuBarIcon = menuBarIcon
        self.shortcuts = shortcuts
        self.pointerReveal = pointerReveal
        self.profiles = profiles
        let builtWells = layout.map { layoutController in
            let model = ZoneWellsModel(layout: layoutController, ownItems: ownItems)
            model.profiles = profiles
            model.runningApps = { [weak secondaryBar] in secondaryBar?.running ?? [] }
            if let delegator = secondaryBar?.delegator {
                model.clickItem = { member, button in
                    Task { @MainActor in _ = await delegator.click(member, button: button) }
                }
            }
            return model
        }
        wells = builtWells
        // SETT-01's order: General, Menu Bar, Secondary Bar, Rules, Profiles, Appearance, Shortcuts, Widgets,
        // Advanced, Permissions, About.
        let bar = secondaryBar != nil && ownItems != nil
        sections =
            [.general, .menuBar] + (bar ? [.secondaryBar] : []) + (rules != nil ? [.rules] : [])
            + (profiles != nil ? [.profiles] : []) + (style != nil ? [.appearance] : [])
            + (shortcuts != nil ? [.shortcuts] : []) + (bar ? [.widgets] : []) + (spacing != nil ? [.advanced] : [])
            + [.permissions, .about]
        self.store = store
        self.language = language
        self.about = about
        self.permissions = permissions
        self.loginItem = loginItem
        self.menuBar = menuBar
        selection = store.settings.settingsWindow.section
        if !sections.contains(selection) {
            selection = .general
        }
        wells?.openSection = { [weak self] section in self?.select(section) }
    }

    /// The frame the window had when it last moved, if it is one to restore.
    public var frame: ScreenRect? {
        store.settings.settingsWindow.frame
    }

    /// Opens at `requested` when Settings has that section, at General when it does not, and at the section shown
    /// last when no section is requested (SETT-02).
    public func open(at requested: SettingsSection?) {
        if let requested {
            select(requested)
        }
    }

    /// Available top-level workspaces filtered by `sections` (`SPEC-NOOKBAR-2026-11-26-001` R2).
    public var workspaces: [SettingsWorkspace] {
        SettingsWorkspace.allCases.filter { !sections(in: $0).isEmpty }
    }

    /// The workspace owning `selection`.
    public var workspace: SettingsWorkspace {
        selection.workspace
    }

    /// Available sub-sections inside `workspace`, in `workspace.sections` order.
    public func sections(in workspace: SettingsWorkspace) -> [SettingsSection] {
        workspace.sections.filter { sections.contains($0) }
    }

    /// The header's workspace buttons in `SettingsWorkspace` order, the one owning `selection` selected (SETT-01). The
    /// header draws these, and `Snapshots.describe` lists them (r1-app-tests-5).
    public var workspaceButtons: [SettingsHeaderButton<SettingsWorkspace>] {
        workspaces.map { SettingsHeaderButton(target: $0, isSelected: $0 == workspace) }
    }

    /// The header's section pills for the current workspace, `selection` selected; none for a workspace with a single
    /// section (R7 of SPEC-FURL-2026-11-28-001).
    public var sectionButtons: [SettingsHeaderButton<SettingsSection>] {
        let list = sections(in: workspace)
        guard list.count > 1 else { return [] }
        return list.map { SettingsHeaderButton(target: $0, isSelected: $0 == selection) }
    }

    /// Switches to `workspace`, keeping `selection` when already in `workspace` or selecting its first available section.
    public func selectWorkspace(_ workspace: SettingsWorkspace) {
        guard selection.workspace != workspace else { return }
        guard let first = sections(in: workspace).first else { return }
        select(first)
    }

    /// Selects the workspace with `number`, 1 to 4 in `SettingsWorkspace` order, as ⌘1 to ⌘4 do; false when this copy
    /// has no section in it (R6 of SPEC-FURL-2026-11-28-001).
    @discardableResult
    public func selectWorkspace(number: Int) -> Bool {
        let all = SettingsWorkspace.allCases
        guard all.indices.contains(number - 1), !sections(in: all[number - 1]).isEmpty else { return false }
        selectWorkspace(all[number - 1])
        return true
    }

    /// Moves `offset` sections within the current workspace, wrapping around inside it, as ⌃Tab and ⌃⇧Tab do (R6.a,
    /// R6.b of SPEC-FURL-2026-11-28-001).
    public func selectSection(offset: Int) {
        let list = sections(in: workspace)
        guard let index = list.firstIndex(of: selection), !list.isEmpty else { return }
        select(list[((index + offset) % list.count + list.count) % list.count])
    }

    /// Shows `section` and remembers it.
    public func select(_ section: SettingsSection) {
        selection = sections.contains(section) ? section : .general
        update { $0.settingsWindow.section = selection }
        updateWatch()
        noteMenuBarShown()
    }

    /// Whether the Settings window is on screen: shown, not minimized, not covered. While it shows Menu Bar or
    /// Permissions, NookBar reads Accessibility every second until it is allowed (HIDE-30).
    public func windowVisibilityChanged(_ visible: Bool) {
        windowVisible = visible
        // While Settings shows, Location and Bluetooth are read too, so Permissions shows their state (R7 of slice 9).
        permissions.setSettingsOpen(visible)
        updateWatch()
        noteMenuBarShown()
        // A recording keeps every global shortcut unregistered: it ends with the window (R5 of slice 7).
        if !visible {
            shortcuts?.cancelRecording()
        }
    }

    private func updateWatch() {
        permissions.setWatching(
            windowVisible && [.menuBar, .profiles, .permissions].contains(selection), for: .settings)
    }

    /// The window closed, which ends its opening (R2 of SPEC-FURL-2026-11-19-001).
    public func windowClosed() {
        windowVisibilityChanged(false)
        menuBarToldThisOpening = false
    }

    /// Tells `onMenuBarShown` when Menu Bar first shows in this opening of the window (R2 of SPEC-FURL-2026-11-19-001).
    private func noteMenuBarShown() {
        guard windowVisible, selection == .menuBar, !menuBarToldThisOpening else { return }
        menuBarToldThisOpening = true
        onMenuBarShown?()
    }

    /// Remembers where the window is, as the user moves or resizes it.
    public func windowChanged(to frame: ScreenRect) {
        guard SettingsWindowState.isUsable(frame) else { return }
        update { $0.settingsWindow.frame = frame }
    }

    public func askToReset() {
        isAskingToReset = true
    }

    public func cancelReset() {
        isAskingToReset = false
    }

    /// Puts `settings.json` back to its defaults. The language lives in NookBar's defaults, not in the file, and stays;
    /// so do the welcome and what NookBar knows of permissions, which are not settings (SETT-04).
    public func confirmReset() {
        isAskingToReset = false
        var reset = NookBarSettings.defaults
        reset.welcome = store.settings.welcome
        reset.permissions = store.settings.permissions
        // Not a setting: the layout stays unsettled until the bar matches the saved layout again (HIDE-22), and the
        // Focus filter's profile to return to and the mode on are state too (R10 of slice 8).
        reset.layoutUnsettled = store.settings.layoutUnsettled
        reset.profiles = store.settings.profiles
        store.update(reset)
        reloadAllSettings()
        selection = .general
        updateWatch()
        noteMenuBarShown()
        onReset?()
    }

    /// Reloads settings from `store` across every connected controller (`SPEC-003` R5).
    public func reloadAllSettings() {
        zones?.reloadSettings()
        layout?.reloadSettings()
        secondaryBar?.reloadSettings()
        shortcuts?.reloadSettings()
        pointerReveal?.reloadSettings()
        rules?.reloadSettings()
        style?.reloadSettings()
        updateWatch()
    }

    /// Hands the store a change, and nothing when nothing changed.
    private func update(_ change: (inout NookBarSettings) -> Void) {
        var settings = store.settings
        change(&settings)
        if settings != store.settings {
            store.update(settings)
        }
    }
}

/// A button of the Settings header (SETT-01): the workspace or section it selects, and whether it is the current one.
public struct SettingsHeaderButton<Target: Hashable & Sendable>: Hashable, Sendable {
    public var target: Target
    public var isSelected: Bool

    public init(target: Target, isSelected: Bool) {
        self.target = target
        self.isSelected = isSelected
    }
}
