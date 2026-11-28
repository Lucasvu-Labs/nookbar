import AppKit
import NookBarCore
import SwiftUI
import UniformTypeIdentifiers

/// The Settings window (`SETT-01`, `SETT-02`, `SPEC-NOOKBAR-2026-11-26-001` R2): one resizable Studio window with a
/// 4-workspace top segmented bar, SwiftUI inside an AppKit window, because NookBar starts from `AppDelegate.main()`
/// rather than a SwiftUI `App`, so that the single-copy check runs before anything else (ADR-WS-2026-10-23-001).
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let defaultSize = NSSize(width: 760, height: 540)
    static let minimumSize = NSSize(
        width: SettingsWindowState.minimumWidth, height: SettingsWindowState.minimumHeight)

    private let model: SettingsModel
    private let displays: @MainActor () -> DisplayFrames
    private var window: NSWindow?
    /// True while NookBar itself moves the window, so that the move is not remembered as the user's.
    private var placing = false

    public convenience init(model: SettingsModel) {
        self.init(model: model, displays: DisplayFrames.current)
    }

    /// `displays` reads the attached displays; tests pass their own.
    init(model: SettingsModel, displays: @escaping @MainActor () -> DisplayFrames) {
        self.model = model
        self.displays = displays
        super.init()
        model.onReset = { [weak self] in self?.placeAtDefault() }
    }

    /// Shows Settings at `section`, or at the section shown last (SETT-02).
    public func show(section: SettingsSection? = nil) {
        model.open(at: section)
        model.about.refresh()
        model.permissions.refresh()
        model.loginItem.refresh()
        let window = placedWindow()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        reportVisibility()
    }

    /// The window, made the first time Settings opens. A window made earlier whose display has been unplugged since
    /// moves to the main display, as a new one would (R8.f of the slice spec).
    func placedWindow() -> NSWindow {
        guard let window else { return makeWindow() }
        let displays = displays()
        let current = ScreenRect(window.frame)
        if let frame = SettingsWindowPlacement.frame(saved: current, screens: displays.all, main: displays.main),
            frame != current
        {
            placing = true
            defer { placing = false }
            window.setFrame(NSRect(frame), display: false)
        }
        return window
    }

    func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: SettingsView(model: model))
        content.sizingOptions = []
        let window = SettingsWindow(contentViewController: content)
        window.keyCommand = { [weak model] event in model.map { Self.handle(event, model: $0) } ?? false }
        window.title = String(localized: "NookBar Settings", bundle: .module)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.minimumSize
        placing = true
        defer { placing = false }
        window.setContentSize(Self.defaultSize)
        let displays = displays()
        if let frame = SettingsWindowPlacement.frame(saved: model.frame, screens: displays.all, main: displays.main) {
            window.setFrame(NSRect(frame), display: false)
        } else {
            window.center()
        }
        window.delegate = self
        self.window = window
        return window
    }

    /// ⌘1 to ⌘4 pick a workspace, and ⌃Tab and ⌃⇧Tab move between its sections, with macOS's default keyboard settings
    /// (R6 of SPEC-FURL-2026-11-28-001). A shortcut being recorded never gets here: the recorder's monitor takes it first.
    static func handle(_ event: NSEvent, model: SettingsModel) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == 48, flags == .control || flags == [.control, .shift] {
            model.selectSection(offset: flags.contains(.shift) ? -1 : 1)
            return true
        }
        if flags == .command, let number = event.charactersIgnoringModifiers.flatMap({ Int($0) }) {
            return model.selectWorkspace(number: number)
        }
        return false
    }

    /// After Reset All Settings: the default size, centered.
    private func placeAtDefault() {
        guard let window else { return }
        placing = true
        defer { placing = false }
        window.setContentSize(Self.defaultSize)
        window.center()
    }

    public func windowDidMove(_ notification: Notification) {
        remember()
    }

    /// Shown, minimized, covered or on another Space: the model reads Accessibility every second only while the window
    /// is on screen (HIDE-30).
    public func windowDidChangeOcclusionState(_ notification: Notification) {
        reportVisibility()
    }

    public func windowWillClose(_ notification: Notification) {
        model.windowClosed()
    }

    private func reportVisibility() {
        guard let window else { return }
        model.windowVisibilityChanged(window.isVisible && window.occlusionState.contains(.visible))
    }

    public func windowDidResize(_ notification: Notification) {
        remember()
    }

    private func remember() {
        guard !placing, let window else { return }
        model.windowChanged(to: ScreenRect(window.frame))
    }
}

/// The visible frames of the attached displays and of the main one, which the window's placement reads.
struct DisplayFrames {
    var all: [ScreenRect]
    var main: ScreenRect?

    static func current() -> DisplayFrames {
        DisplayFrames(
            all: NSScreen.screens.map { ScreenRect($0.visibleFrame) },
            main: NSScreen.main.map { ScreenRect($0.visibleFrame) })
    }
}

/// Where the Settings window opens (R8.f of the slice spec).
enum SettingsWindowPlacement {
    /// The remembered frame when it still lies on an attached display; its size, centered on the main display, when
    /// the display it was on is gone; nil when no frame is remembered.
    static func frame(saved: ScreenRect?, screens: [ScreenRect], main: ScreenRect?) -> ScreenRect? {
        guard let saved else { return nil }
        if screens.contains(where: { $0.intersects(saved) }) {
            return saved
        }
        guard let main else { return nil }
        let width = min(saved.width, main.width)
        let height = min(saved.height, main.height)
        return ScreenRect(x: main.midX - width / 2, y: main.midY - height / 2, width: width, height: height)
    }
}

extension ScreenRect {
    init(_ rect: NSRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }
}

extension NSRect {
    init(_ rect: ScreenRect) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

/// The Settings window, which hands its key equivalents to `keyCommand` first (R6 of SPEC-FURL-2026-11-28-001).
final class SettingsWindow: NSWindow {
    var keyCommand: ((NSEvent) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyCommand?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

extension SettingsWorkspace {
    var title: String {
        switch self {
        case .studio: String(localized: "Studio", bundle: .module)
        case .look: String(localized: "Look & Profiles", bundle: .module)
        case .automation: String(localized: "Automation", bundle: .module)
        case .system: String(localized: "System", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .studio: "square.grid.2x2"
        case .look: "paintbrush"
        case .automation: "bolt.badge.clock"
        case .system: "gearshape"
        }
    }
}

extension SettingsSection {
    /// The sub-tab's name for the section; only sections that are built show.
    var title: String {
        switch self {
        case .general: String(localized: "General", bundle: .module)
        case .menuBar: String(localized: "Menu Bar", bundle: .module)
        case .secondaryBar: String(localized: "Secondary Bar", bundle: .module)
        case .rules: String(localized: "Rules", bundle: .module)
        case .profiles: String(localized: "Profiles", bundle: .module)
        case .appearance: String(localized: "Appearance", bundle: .module)
        case .shortcuts: String(localized: "Shortcuts", bundle: .module)
        case .widgets: String(localized: "Widgets", bundle: .module)
        case .advanced: String(localized: "Advanced", bundle: .module)
        case .permissions: String(localized: "Permissions", bundle: .module)
        case .about: String(localized: "About", bundle: .module)
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .secondaryBar: "rectangle.split.3x1"
        case .rules: "bolt.badge.clock"
        case .profiles: "rectangle.stack"
        case .appearance: "paintbrush"
        case .shortcuts: "keyboard"
        case .widgets: "square.grid.2x2"
        case .advanced: "slider.horizontal.3"
        case .permissions: "hand.raised"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            SettingsWorkspaceHeader(model: model)
            Divider()
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            minWidth: SettingsWindowController.minimumSize.width,
            minHeight: SettingsWindowController.minimumSize.height
        )
    }

    @ViewBuilder
    private var detailPane: some View {
        switch model.selection {
        case .menuBar:
            MenuBarPane(
                model: model.menuBar, permissions: model.permissions, zones: model.zones, layout: model.layout,
                wells: model.wells, secondaryBar: model.secondaryBar, pointerReveal: model.pointerReveal,
                appIcon: model.appIcon, menuBarIcon: model.menuBarIcon, openSection: { model.select($0) })
        case .secondaryBar:
            if let bar = model.secondaryBar, let ownItems = model.ownItems {
                SecondaryBarPane(
                    bar: bar, ownItems: ownItems, permissions: model.permissions, appIcon: model.appIcon)
            }
        case .rules:
            if let rules = model.rules {
                RulesPane(rules: rules, permissions: model.permissions, appIcon: model.appIcon)
            }
        case .profiles:
            if let profiles = model.profiles {
                ProfilesPane(
                    profiles: profiles, layout: profiles.layout, permissions: model.permissions,
                    menuBar: model.menuBar, style: model.style, appIcon: model.appIcon,
                    openSection: { model.select($0) })
            }
        case .appearance:
            if let style = model.style {
                AppearancePane(style: style)
            }
        case .shortcuts:
            if let shortcuts = model.shortcuts {
                ShortcutsPane(
                    shortcuts: shortcuts, secondaryBar: model.secondaryBar, profiles: model.profiles,
                    appIcon: model.appIcon)
            }
        case .widgets:
            if let ownItems = model.ownItems {
                WidgetsPane(ownItems: ownItems)
            }
        case .advanced:
            if let spacing = model.spacing {
                AdvancedPane(spacing: spacing, backup: model.backup)
            }
        case .permissions: PermissionsPane(model: model.permissions)
        case .about: AboutPane(model: model.about)
        default: GeneralPane(model: model)
        }
    }
}

/// Top 4-workspace segmented header + sub-section pill bar (`SPEC-NOOKBAR-2026-11-26-001` R2, `ADR-FURL-2026-11-26-004`).
private struct SettingsWorkspaceHeader: View {
    @Bindable var model: SettingsModel

    var body: some View {
        let sectionButtons = model.sectionButtons
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(model.workspaceButtons, id: \.target) { button in
                    let workspace = button.target
                    let isSelected = button.isSelected
                    Button {
                        model.selectWorkspace(workspace)
                    } label: {
                        Label(workspace.title, systemImage: workspace.symbol)
                            .font(.callout.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.78))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isSelected ? Color.accentColor : Color.clear)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help(Text(verbatim: "⌘\((SettingsWorkspace.allCases.firstIndex(of: workspace) ?? 0) + 1)"))
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            // VoiceOver reads the workspaces as one group, each by its name, the current one selected (R6.c).
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Workspaces", bundle: .module))

            if !sectionButtons.isEmpty {
                HStack(spacing: 6) {
                    ForEach(sectionButtons, id: \.target) { button in
                        let section = button.target
                        let isCurrent = button.isSelected
                        Button {
                            model.select(section)
                        } label: {
                            // The current pill reads in the primary colour on a tint, with a border that does not hang
                            // on the accent's hue (R11 of SPEC-FURL-2026-11-28-001, r3-c2-c3-app-display-accommodations-2).
                            Label(section.title, systemImage: section.symbol)
                                .font(.caption.weight(isCurrent ? .semibold : .medium))
                                .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(isCurrent ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isCurrent ? Color.primary.opacity(0.45) : Color.primary.opacity(0.08),
                                            lineWidth: isCurrent ? 1 : 0.75)
                                )
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Sections", bundle: .module))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.02))
    }
}

struct GeneralPane: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                LoginItemControls(model: model.loginItem)
            }
            Section {
                Picker(
                    String(localized: "Language", bundle: .module),
                    selection: Binding(get: { model.language.selection }, set: { model.language.choose($0) })
                ) {
                    ForEach(model.language.options, id: \.self) { option in
                        Text(model.language.name(of: option)).tag(option)
                    }
                }
                if model.language.restartIsPending {
                    Text("The language changes the next time NookBar starts.", bundle: .module)
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Restart Now", bundle: .module)) { model.language.restartNow() }
                }
            }
            Section {
                Button(String(localized: "Reset All Settings…", bundle: .module)) { model.askToReset() }
            }
        }
        .formStyle(.grouped)
        .alert(
            String(localized: "Restart NookBar to use the new language?", bundle: .module),
            isPresented: Binding(
                get: { model.language.isAskingToRestart }, set: { model.language.isAskingToRestart = $0 })
        ) {
            Button(String(localized: "Restart Now", bundle: .module)) { model.language.restartNow() }
            Button(String(localized: "Later", bundle: .module), role: .cancel) { model.language.restartLater() }
        }
        .alert(String(localized: "Reset all settings?", bundle: .module), isPresented: $model.isAskingToReset) {
            Button(String(localized: "Reset", bundle: .module), role: .destructive) { model.confirmReset() }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) { model.cancelReset() }
        } message: {
            Text("NookBar's settings go back to their defaults. The language stays as it is.", bundle: .module)
        }
    }
}

/// Open at login, with its note while macOS waits for approval and the last error (LOGIN-01); General and the welcome
/// window's third step show it.
struct LoginItemControls: View {
    @Bindable var model: LoginItemModel

    var body: some View {
        Toggle(
            String(localized: "Open at login", bundle: .module),
            isOn: Binding(get: { model.isOn }, set: { model.set($0) })
        )
        .toggleStyle(.switch)
        if model.needsApproval {
            HStack {
                Text("Needs approval in System Settings", bundle: .module)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Open System Settings", bundle: .module)) { model.openSystemSettings() }
            }
        }
        if let problem = model.problem {
            Text(problem).foregroundStyle(.red)
        }
    }
}

struct AboutPane: View {
    @Bindable var model: AboutModel

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "NookBar").font(.title2.bold())
                        Text(String(localized: "Version \(model.version)", bundle: .module))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let message = model.setAsideMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                }
            }
            Section {
                Button(
                    model.copied
                        ? String(localized: "Copied", bundle: .module)
                        : String(localized: "Copy Diagnostics", bundle: .module)
                ) { model.copyDiagnostics() }
                Button(String(localized: "Open Data Folder", bundle: .module)) { model.openDataFolder() }
                if let copy = model.revealable {
                    Button(String(localized: "Reveal \(copy) in Finder", bundle: .module)) { model.revealSetAside() }
                }
                Button(String(localized: "Export Logs…", bundle: .module)) { exportLogs() }
                Button(String(localized: "Show Welcome", bundle: .module)) { model.showWelcome() }
            }
            if let problem = model.problem {
                Text(problem).foregroundStyle(.red)
            }
            if let exported = model.exported {
                Text(String(localized: "Exported \(exported) log entries.", bundle: .module))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refresh() }
    }

    /// The save panel is the one part of Export Logs… that stays in the view; the model writes nothing without a file.
    private func exportLogs() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NookBar.log"
        panel.allowedContentTypes = [.log]
        model.exportLogs(to: panel.runModal() == .OK ? panel.url : nil)
    }
}
