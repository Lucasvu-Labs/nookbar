import AppKit
import NookBarCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The sections of the Settings window.
public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general
    case menuBar
    case secondaryBar
    case rules
    case profiles
    case appearance
    case shortcuts
    case widgets
    case advanced
    case permissions
    case about

    public var id: Self { self }

    var title: String {
        switch self {
        case .general: String(localized: "General", bundle: .module)
        case .menuBar: String(localized: "Menu Bar", bundle: .module)
        case .secondaryBar: String(localized: "Secondary Bar", bundle: .module)
        case .rules: String(localized: "Rules", bundle: .module)
        case .profiles: String(localized: "Profiles", bundle: .module)
        case .appearance: String(localized: "Appearance", bundle: .module)
        case .shortcuts: String(localized: "Shortcuts", bundle: .module)
        case .widgets: "Widgets"
        case .advanced: String(localized: "Advanced", bundle: .module)
        case .permissions: String(localized: "Permissions", bundle: .module)
        case .about: String(localized: "About", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .secondaryBar: "menubar.dock.rectangle"
        case .rules: "bolt"
        case .profiles: "rectangle.stack"
        case .appearance: "paintbrush"
        case .shortcuts: "command"
        case .widgets: "cube.fill"
        case .advanced: "slider.horizontal.3"
        case .permissions: "lock.shield"
        case .about: "info.circle"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Configure NookBar basics, menu bar behavior, icon style, and permissions."
        case .menuBar: "Drag items between zones or use each item's menu to reorder your menu bar."
        case .secondaryBar: "Show hidden items in a floating bar below the menu bar."
        case .rules: "Let your menu bar respond to apps, schedules, and automation URLs."
        case .profiles: "Save, switch, lock, import, and export complete menu bar layouts."
        case .appearance: "Customize the appearance of your menu bar with colors, shadows, and effects."
        case .shortcuts: "Trigger NookBar actions and click hidden menu bar items from anywhere."
        case .widgets: "Create your own menu bar items with custom icons, badges, and actions."
        case .advanced: "Fine-tune system-wide status item spacing, icon capture, and diagnostics."
        case .permissions: "Manage macOS privacy permissions for moving, clicking, and capturing items."
        case .about: "Version details, runtime diagnostics, and quick support tools for NookBar."
        }
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var selection: SettingsSection? = .general
}

/// Hosts the settings in a plain window. Furl is an agent app driven from its status item, where the SwiftUI
/// Settings scene cannot be opened reliably, so the window is managed here.
@MainActor
public final class SettingsWindowController: NSWindowController {
    private let navigation = SettingsNavigation()

    init(model: FurlModel) {
        let navigation = self.navigation
        let window = NSWindow(
            contentViewController: NSHostingController(rootView: SettingsView(model: model, navigation: navigation)))
        window.title = String(localized: "Furl Settings", bundle: .module)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.setContentSize(NSSize(width: 880, height: 620))
        window.contentMinSize = NSSize(width: 760, height: 520)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("FurlSettings")
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("SettingsWindowController is created in code")
    }

    /// Brings the window forward; an agent app has to activate itself first or the window opens behind others.
    func present(section: SettingsSection?) {
        if let section { navigation.selection = section }
        guard let window else { return }
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    let model: FurlModel
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $navigation.selection) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        } detail: {
            VStack(spacing: 0) {
                if let notice = model.notice {
                    NoticeBanner(text: notice) { model.notice = nil }
                }
                switch navigation.selection ?? .general {
                case .general: GeneralPane(model: model)
                case .menuBar: MenuBarPane(model: model)
                case .secondaryBar: SecondaryBarPane(model: model)
                case .rules: RulesPane(model: model, rules: model.rules)
                case .profiles: ProfilesPane(model: model)
                case .appearance: AppearancePane(model: model)
                case .shortcuts: ShortcutsPane(model: model)
                case .widgets: WidgetsPane(model: model)
                case .advanced: AdvancedPane(model: model)
                case .permissions: PermissionsPane(model: model)
                case .about: AboutPane(model: model)
                }
            }
            .navigationTitle((navigation.selection ?? .general).title)
            .toolbar {
                ToolbarItemGroup(placement: .automatic) {
                    Button {
                        model.openQuickSearch()
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .help(String(localized: "Quick Search", bundle: .module))
                    Button {
                        model.openSecondaryBar(group: nil)
                    } label: {
                        Image(systemName: "menubar.dock.rectangle")
                    }
                    .help(String(localized: "Secondary Bar", bundle: .module))
                    Button {
                        Task { await model.rescan() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(String(localized: "Read Again", bundle: .module))
                }
            }
        }
    }
}

struct PaneHeaderCard: View {
    let section: SettingsSection

    var body: some View {
        Section {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.75)],
                                startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .frame(width: 48, height: 48)
                    Image(systemName: section.symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(verbatim: section.title)
                    .font(.title2.weight(.bold))
                Text(verbatim: section.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

struct NoticeBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(verbatim: text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Dismiss", bundle: .module))
        }
        .padding(10)
        .background(.orange.opacity(0.12))
    }
}

// MARK: - General

struct GeneralPane: View {
    @Bindable var model: FurlModel
    @State private var launchesAtLogin = false
    @State private var loginError: String?
    @State private var confirmingRestart = false

    var body: some View {
        Form {
            PaneHeaderCard(section: .general)
            LanguageSection(language: model.language, confirmingRestart: $confirmingRestart)
            Section {
                Toggle(isOn: $model.settings.showsOnClick) {
                    Text("Click the Furl icon or an empty part of the menu bar", bundle: .module)
                }
                Toggle(isOn: $model.settings.showsOnHover) {
                    Text("Hover over an empty part of the menu bar", bundle: .module)
                }
                if model.settings.showsOnHover {
                    LabeledContent {
                        Slider(value: rounded($model.settings.hoverDelay, to: 0.1), in: 0.1...2)
                    } label: {
                        Text(
                            "Hover delay: \(model.settings.hoverDelay.formatted(.number.precision(.fractionLength(1)))) s",
                            bundle: .module)
                    }
                }
                Toggle(isOn: $model.settings.showsOnScroll) {
                    Text("Scroll in the menu bar: up shows, down hides", bundle: .module)
                }
            } header: {
                Text("Show hidden items when you", bundle: .module)
            }
            Section {
                Toggle(isOn: $model.settings.autoCollapses) {
                    Text("Hide them again automatically", bundle: .module)
                }
                if model.settings.autoCollapses {
                    LabeledContent {
                        Slider(value: rounded($model.settings.autoCollapseDelay, to: 1), in: 1...60)
                    } label: {
                        Text("After \(Int(model.settings.autoCollapseDelay)) s away from the menu bar", bundle: .module)
                    }
                }
                Toggle(isOn: $model.settings.keepsAllShownOnWideDisplays) {
                    Text("Keep everything shown on displays wider than 2560 points when it fits", bundle: .module)
                }
                Toggle(isOn: $model.settings.usesSecondaryBarWhenCrowded) {
                    Text("Use the secondary bar when the menu bar is too crowded", bundle: .module)
                }
                Toggle(isOn: $model.settings.movesItemsAwayFromNotch) {
                    Text("Move items the notch would cover into the hidden zone", bundle: .module)
                }
            } header: {
                Text("Hiding", bundle: .module)
            }
            Section {
                Picker(selection: $model.settings.newItemZone) {
                    ForEach(MenuBarZone.allCases, id: \.self) { zone in
                        Text(verbatim: Texts.name(of: zone)).tag(zone)
                    }
                } label: {
                    Text("Put new items in", bundle: .module)
                }
            } footer: {
                Text(
                    "macOS adds new items at the far left. With Accessibility access Furl moves them to this zone.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $model.settings.showsDividerLines) {
                    Text("Show divider lines while hidden items are shown", bundle: .module)
                }
                Toggle(isOn: $model.settings.hidesFurlIcon) {
                    Text("Hide the Furl icon", bundle: .module)
                }
                Picker(selection: $model.settings.menuBarIcon) {
                    ForEach(MenuBarIconStyle.allCases, id: \.self) { icon in
                        Label {
                            Text(verbatim: Self.iconLabel(icon))
                        } icon: {
                            Image(systemName: icon.symbolName)
                        }
                        .tag(icon)
                    }
                } label: {
                    Text(verbatim: "Menu Bar Icon")
                }
                Toggle(isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin)) {
                    Text("Open Furl at login", bundle: .module)
                }
                if let loginError {
                    Text(verbatim: loginError).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Furl", bundle: .module)
            } footer: {
                if model.settings.hidesFurlIcon {
                    Text(
                        "Reach Furl with a shortcut, by clicking an empty part of the menu bar, or with the link furl://settings.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                }
            }
            PermissionsQuickSection(model: model)
        }
        .formStyle(.grouped)
        .onAppear { launchesAtLogin = model.services.loginItem.isEnabled() }
        .confirmationDialog(
            Text("Restart Furl to change the language?", bundle: .module), isPresented: $confirmingRestart,
            titleVisibility: .visible
        ) {
            Button {
                model.language.restart()
            } label: {
                Text("Restart Now", bundle: .module)
            }
            Button(role: .cancel) {
            } label: {
                Text("Later", bundle: .module)
            }
        } message: {
            Text("Furl quits and opens again in the language you chose.", bundle: .module)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try model.services.loginItem.setEnabled(enabled)
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchesAtLogin = model.services.loginItem.isEnabled()
    }

    private static func iconLabel(_ style: MenuBarIconStyle) -> String {
        switch style {
        case .chevron: "Chevron (<)"
        case .ellipsis: "Ellipsis (•••)"
        case .lines: "Bars (≡)"
        case .sparkles: "Sparkles (✦)"
        case .circle: "Dots (••)"
        }
    }
}

// MARK: - Secondary Bar

struct SecondaryBarPane: View {
    @Bindable var model: FurlModel

    var body: some View {
        Form {
            PaneHeaderCard(section: .secondaryBar)
            Section {
                VStack(spacing: 12) {
                    SecondaryBarView(model: model, group: nil) {}
                        .allowsHitTesting(false)
                    HStack {
                        Button {
                            model.openSecondaryBar(group: nil)
                        } label: {
                            Label {
                                Text("Secondary Bar", bundle: .module)
                            } icon: {
                                Image(systemName: "menubar.dock.rectangle")
                            }
                        }
                        Button {
                            Task { await model.rescan() }
                        } label: {
                            Label {
                                Text("Read Again", bundle: .module)
                            } icon: {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section {
                Toggle(isOn: $model.settings.usesSecondaryBarWhenCrowded) {
                    Text("Use the secondary bar when the menu bar is too crowded", bundle: .module)
                }
                Toggle(isOn: $model.settings.capturesIconImages) {
                    Text("Show pictures of hidden items", bundle: .module)
                }
                Toggle(isOn: $model.settings.autoCollapses) {
                    Text("Hide them again automatically", bundle: .module)
                }
                if model.settings.autoCollapses {
                    LabeledContent {
                        Slider(value: rounded($model.settings.autoCollapseDelay, to: 1), in: 1...60)
                    } label: {
                        Text("After \(Int(model.settings.autoCollapseDelay)) s away from the menu bar", bundle: .module)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The interface language, followed by when it changes: menus, notifications and permission prompts take the
/// language Furl starts in, so a new one waits for a restart (ADR-WS-2026-10-22-004).
private struct LanguageSection: View {
    let language: LanguageModel
    @Binding var confirmingRestart: Bool

    var body: some View {
        Section {
            Picker(selection: choice) {
                Text("Same as macOS", bundle: .module).tag(String?.none)
                ForEach(language.available, id: \.self) { code in
                    Text(verbatim: language.name(of: code)).tag(String?.some(code))
                }
            } label: {
                Text("Language", bundle: .module)
            }
            if language.waitsForRestart {
                LabeledContent {
                    Button {
                        language.restart()
                    } label: {
                        Text("Restart Now", bundle: .module)
                    }
                } label: {
                    Text("Furl changes its language the next time it opens.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = language.restartError {
                Text("Furl couldn't open itself again: \(error)", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    /// Saving a new choice asks right away whether to restart.
    private var choice: Binding<String?> {
        Binding {
            language.chosen
        } set: { code in
            language.choose(code)
            confirmingRestart = language.waitsForRestart
        }
    }
}

// MARK: - Advanced

struct AdvancedPane: View {
    @Bindable var model: FurlModel
    @State private var spacing = Double(FurlSettings.systemItemSpacing)
    @State private var padding = Double(FurlSettings.systemSelectionPadding)
    @State private var confirmingReset = false

    var body: some View {
        Form {
            PaneHeaderCard(section: .advanced)
            Section {
                LabeledContent {
                    Slider(value: rounded($spacing, to: 1), in: 2...16)
                } label: {
                    Text("Space between items: \(Int(spacing)) pt", bundle: .module)
                }
                LabeledContent {
                    Slider(value: rounded($padding, to: 1), in: 2...12)
                } label: {
                    Text("Padding around items: \(Int(padding)) pt", bundle: .module)
                }
                HStack {
                    Button {
                        model.applySpacing(spacing: Int(spacing), padding: Int(padding))
                    } label: {
                        Text("Apply Spacing", bundle: .module)
                    }
                    Button {
                        model.applySpacing(spacing: nil, padding: nil)
                        spacing = Double(FurlSettings.systemItemSpacing)
                        padding = Double(FurlSettings.systemSelectionPadding)
                    } label: {
                        Text("Restore Apple's Spacing", bundle: .module)
                    }
                }
            } header: {
                Text("Spacing", bundle: .module)
            } footer: {
                Text(
                    "This changes the spacing for every app. Apps pick it up when they restart; logging out applies it everywhere.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
            Section {
                Toggle(isOn: $model.settings.capturesIconImages) {
                    Text("Show pictures of hidden items", bundle: .module)
                }
                Toggle(isOn: $model.settings.checksIconChanges) {
                    Text("Check items' icons for rules that watch them", bundle: .module)
                }
                if model.settings.checksIconChanges {
                    LabeledContent {
                        Slider(value: rounded($model.settings.iconCheckInterval, to: 10), in: 10...600)
                    } label: {
                        Text("Every \(Int(model.settings.iconCheckInterval)) s", bundle: .module)
                    }
                }
            } header: {
                Text("Icons", bundle: .module)
            } footer: {
                Text(
                    "Both need Screen Recording access. Without it the secondary bar shows app icons.", bundle: .module
                )
                .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent {
                    switch model.scannerHealth {
                    case .running(let version)?: Text("Running (\(version))", bundle: .module)
                    case .unreachable?: Text("Not answering; Furl reads items itself", bundle: .module)
                    case nil: Text("Checking…", bundle: .module)
                    }
                } label: {
                    Text("Scanner service", bundle: .module)
                }
                LabeledContent {
                    if model.canMove {
                        Text("Allowed", bundle: .module).foregroundStyle(.green)
                    } else {
                        HStack(spacing: 8) {
                            Text(verbatim: "Waiting for Accessibility").foregroundStyle(.orange)
                            Button {
                                model.services.permissions.request(.accessibility)
                            } label: {
                                Text("Allow…", bundle: .module)
                            }
                        }
                    }
                } label: {
                    Text(verbatim: Texts.name(of: .accessibility))
                }
                LabeledContent {
                    Text(verbatim: "\(model.items.count)")
                        .monospacedDigit()
                } label: {
                    Text(verbatim: "Discovered Items")
                }
                LabeledContent {
                    Text(verbatim: "\(model.arrangement.hidden.count + model.arrangement.alwaysHidden.count)")
                        .monospacedDigit()
                } label: {
                    Text(verbatim: "Hidden Items")
                }
            } header: {
                Text(verbatim: "Runtime")
            }
            Section {
                HStack {
                    Text(verbatim: "Menu Bar Process")
                    Spacer()
                    Button {
                        Task { await model.rescan() }
                    } label: {
                        Text("Read Again", bundle: .module)
                    }
                    Button {
                        model.menuBar.show(.alwaysHidden, animated: true)
                        Task { await model.rescan() }
                    } label: {
                        Text(verbatim: "Reveal All Zones")
                    }
                }
            } header: {
                Text(verbatim: "Troubleshooting")
            }
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Copy to Another Mac").font(.headline)
                        Text(verbatim: "Save profiles to a JSON file.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        exportProfiles()
                    } label: {
                        Text("Export…", bundle: .module)
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Copy from Another Mac").font(.headline)
                        Text(verbatim: "Import profiles from a JSON file.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        importProfiles()
                    } label: {
                        Text("Import…", bundle: .module)
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Default Configuration").font(.headline)
                        Text(verbatim: "Restore NookBar's settings to their default values.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        confirmingReset = true
                    } label: {
                        Text("Reset All Settings…", bundle: .module)
                    }
                }
            } header: {
                Text(verbatim: "Configuration")
            }
            Section {
                LabeledContent {
                    Text(verbatim: model.services.version)
                } label: {
                    Text("Version", bundle: .module)
                }
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit Furl", bundle: .module)
                }
            } header: {
                Text("About", bundle: .module)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            let current = model.services.spacing.current()
            spacing = Double(current.spacing ?? model.settings.itemSpacing ?? FurlSettings.systemItemSpacing)
            padding = Double(current.padding ?? model.settings.selectionPadding ?? FurlSettings.systemSelectionPadding)
        }
        .confirmationDialog(
            Text("Reset all settings?", bundle: .module), isPresented: $confirmingReset, titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                model.resetAllSettings()
                spacing = Double(FurlSettings.systemItemSpacing)
                padding = Double(FurlSettings.systemSelectionPadding)
            } label: {
                Text("Reset Settings", bundle: .module)
            }
        } message: {
            Text("The language, profiles, rules, spacers and groups stay.", bundle: .module)
        }
    }

    private func importProfiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.importProfiles(from: url)
    }

    private func exportProfiles() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "NookBar Profiles.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportProfiles(to: url)
    }
}

// MARK: - Widgets

struct WidgetsPane: View {
    let model: FurlModel
    private static let symbols = [
        "sparkles", "magnifyingglass", "menubar.dock.rectangle", "moon.fill", "bolt.fill", "terminal", "cpu", "globe",
    ]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.accentColor, Color.accentColor.opacity(0.75)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                            .frame(width: 48, height: 48)
                        Image(systemName: "cube.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    HStack(spacing: 6) {
                        Text(verbatim: "Widgets")
                            .font(.title2.weight(.bold))
                        Text(verbatim: "Beta")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor, in: Capsule())
                    }
                    Text(verbatim: SettingsSection.widgets.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                if model.layout.widgets.isEmpty {
                    Text(
                        verbatim:
                            "No custom widgets yet. Add a widget below to place a custom action button directly in your menu bar."
                    )
                    .foregroundStyle(.secondary)
                }
                ForEach(model.layout.widgets) { widget in
                    WidgetRow(model: model, widget: widget, symbols: Self.symbols)
                }
                HStack {
                    Button {
                        addWidget(
                            MenuBarWidget(
                                name: "Quick Search", symbol: "magnifyingglass", badgeText: "", action: .quickSearch))
                    } label: {
                        Label {
                            Text(verbatim: "Add Widget")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    Menu {
                        Button {
                            addWidget(
                                MenuBarWidget(
                                    name: "Quick Search", symbol: "magnifyingglass", badgeText: "⌘",
                                    action: .quickSearch))
                        } label: {
                            Text(verbatim: "Quick Search Button")
                        }
                        Button {
                            addWidget(
                                MenuBarWidget(
                                    name: "Secondary Bar", symbol: "menubar.dock.rectangle", badgeText: "",
                                    action: .secondaryBar))
                        } label: {
                            Text(verbatim: "Secondary Bar Button")
                        }
                        Button {
                            addWidget(
                                MenuBarWidget(
                                    name: "Focus Mode", symbol: "moon.fill", badgeText: "Focus", action: .focusMode))
                        } label: {
                            Text(verbatim: "Focus Mode Toggle")
                        }
                        Button {
                            addWidget(
                                MenuBarWidget(
                                    name: "Toggle Hidden", symbol: "eye", badgeText: "", action: .toggleHidden))
                        } label: {
                            Text(verbatim: "Show/Hide Items Button")
                        }
                    } label: {
                        Label {
                            Text(verbatim: "Templates")
                        } icon: {
                            Image(systemName: "lightbulb")
                        }
                    }
                }
            } header: {
                Text(verbatim: "Custom Menu Bar Widgets")
            }
        }
        .formStyle(.grouped)
    }

    private func addWidget(_ widget: MenuBarWidget) {
        var layout = model.layout
        layout.widgets.append(widget)
        model.saveLayout(layout)
    }
}

private struct WidgetRow: View {
    let model: FurlModel
    let widget: MenuBarWidget
    let symbols: [String]
    @State private var name = ""
    @State private var badgeText = ""

    var body: some View {
        HStack {
            Toggle(
                isOn: Binding(
                    get: { widget.isEnabled },
                    set: { enabled in change { $0.isEnabled = enabled } })
            ) {
                EmptyView()
            }
            .labelsHidden()
            Picker(
                selection: Binding(
                    get: { widget.symbol },
                    set: { symbol in change { $0.symbol = symbol } })
            ) {
                ForEach(symbols, id: \.self) { symbol in
                    Image(systemName: symbol).tag(symbol)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .frame(width: 56)
            TextField(text: $name) {
                Text("Name", bundle: .module)
            }
            .onChange(of: name) { _, newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed != widget.name else { return }
                change { $0.name = String(trimmed.prefix(40)) }
            }
            TextField(text: $badgeText, prompt: Text(verbatim: "Badge")) {
                EmptyView()
            }
            .frame(width: 72)
            .onChange(of: badgeText) { _, newValue in
                guard newValue != widget.badgeText else { return }
                change { $0.badgeText = String(newValue.prefix(12)) }
            }
            Picker(
                selection: Binding(
                    get: { widget.action },
                    set: { action in change { $0.action = action } })
            ) {
                Text(verbatim: "Quick Search").tag(WidgetAction.quickSearch)
                Text(verbatim: "Secondary Bar").tag(WidgetAction.secondaryBar)
                Text(verbatim: "Toggle Hidden").tag(WidgetAction.toggleHidden)
                Text(verbatim: "Focus Mode").tag(WidgetAction.focusMode)
                Text(verbatim: "Settings").tag(WidgetAction.settings)
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .frame(width: 135)
            Button {
                model.triggerWidget(widget.action)
            } label: {
                Text(verbatim: "Run")
            }
            Button {
                var layout = model.layout
                layout.widgets.removeAll { $0.id == widget.id }
                model.saveLayout(layout)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .onAppear {
            name = widget.name
            badgeText = widget.badgeText
        }
    }

    private func change(_ edit: (inout MenuBarWidget) -> Void) {
        var layout = model.layout
        guard let index = layout.widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        edit(&layout.widgets[index])
        model.saveLayout(layout)
    }
}

// MARK: - About

struct AboutPane: View {
    let model: FurlModel
    @State private var copiedDiagnostics = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 84, height: 84)
                        .shadow(radius: 6, y: 3)
                    HStack(spacing: 6) {
                        Text(verbatim: "NookBar")
                            .font(.largeTitle.weight(.bold))
                        Text(verbatim: "Pro")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(verbatim: model.services.version)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(verbatim: "Native macOS menu bar manager built with Swift 6.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section {
                LabeledContent {
                    Text(verbatim: model.services.version)
                } label: {
                    Text("Version", bundle: .module)
                }
                LabeledContent {
                    switch model.scannerHealth {
                    case .running(let version)?: Text("Running (\(version))", bundle: .module)
                    case .unreachable?: Text("Not answering; Furl reads items itself", bundle: .module)
                    case nil: Text("Checking…", bundle: .module)
                    }
                } label: {
                    Text("Scanner service", bundle: .module)
                }
                HStack {
                    Button {
                        Task { await model.rescan() }
                    } label: {
                        Text("Read Again", bundle: .module)
                    }
                    Button {
                        model.openSettings(section: .permissions)
                    } label: {
                        Text("Permissions", bundle: .module)
                    }
                }
            } header: {
                Text(verbatim: "Status")
            }
            Section {
                HStack {
                    Image(systemName: "folder.fill").foregroundStyle(Color.accentColor)
                    Text(verbatim: "Application Data Folder")
                    Spacer()
                    Button {
                        if let appSupport = FileManager.default.urls(
                            for: .applicationSupportDirectory, in: .userDomainMask
                        ).first {
                            let dir = appSupport.appending(path: "com.lucasvu-labs.nookbar")
                            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(dir)
                        }
                    } label: {
                        Text(verbatim: "Open in Finder")
                    }
                }
                HStack {
                    Image(systemName: "ladybug.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Debug Diagnostics")
                        Text(verbatim: "Copy version, item count, and permission summary to the clipboard.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        let summary =
                            "NookBar \(model.services.version) | macOS \(ProcessInfo.processInfo.operatingSystemVersionString) | items=\(model.items.count) | hidden=\(model.arrangement.hidden.count) | alwaysHidden=\(model.arrangement.alwaysHidden.count) | accessibility=\(model.canMove)"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(summary, forType: .string)
                        copiedDiagnostics = true
                    } label: {
                        Text(verbatim: copiedDiagnostics ? "Copied ✓" : "Copy Diagnostics")
                    }
                }
            } header: {
                Text(verbatim: "Support & Diagnostics")
            }
            Section {
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit Furl", bundle: .module)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Permissions

struct PermissionsQuickSection: View {
    let model: FurlModel
    @State private var states: [Permission: PermissionState] = [:]

    var body: some View {
        Section {
            ForEach([Permission.accessibility, .screenRecording], id: \.self) { permission in
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: states[permission] == .granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(states[permission] == .granted ? .green : .secondary)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: Texts.name(of: permission)).font(.headline)
                        Text(verbatim: Texts.purpose(of: permission)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if states[permission] == .granted {
                        Text("Allowed", bundle: .module).foregroundStyle(.secondary)
                    } else {
                        Button {
                            model.services.permissions.request(permission)
                            refresh()
                        } label: {
                            Text("Allow…", bundle: .module)
                        }
                        .buttonStyle(.borderedProminent)
                        Button {
                            model.services.permissions.openSettings(for: permission)
                        } label: {
                            Text("Open System Settings", bundle: .module)
                        }
                    }
                }
            }
        } header: {
            Text("Permissions", bundle: .module)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        states = Dictionary(
            uniqueKeysWithValues: Permission.allCases.map { ($0, model.services.permissions.state(of: $0)) })
    }
}

struct PermissionsPane: View {
    let model: FurlModel
    @State private var states: [Permission: PermissionState] = [:]

    var body: some View {
        Form {
            PaneHeaderCard(section: .permissions)
            ForEach(Permission.allCases, id: \.self) { permission in
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: states[permission] == .granted ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(states[permission] == .granted ? .green : .secondary)
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: Texts.name(of: permission)).font(.headline)
                            Text(verbatim: Texts.purpose(of: permission)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if states[permission] == .granted {
                            Text("Allowed", bundle: .module).foregroundStyle(.secondary)
                        } else {
                            Button {
                                model.services.permissions.request(permission)
                                refresh()
                            } label: {
                                Text("Allow…", bundle: .module)
                            }
                            Button {
                                model.services.permissions.openSettings(for: permission)
                            } label: {
                                Text("Open System Settings", bundle: .module)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        states = Dictionary(
            uniqueKeysWithValues: Permission.allCases.map { ($0, model.services.permissions.state(of: $0)) })
    }
}

/// A slider value kept to whole steps without the tick marks `step:` draws.
func rounded(_ value: Binding<Double>, to step: Double) -> Binding<Double> {
    Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step })
}
