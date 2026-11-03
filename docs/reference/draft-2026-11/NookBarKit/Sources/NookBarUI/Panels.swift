import AppKit
import NookBarCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The Furl menu

/// The menu behind a right-click on the Furl icon (HIDE-02).
@MainActor
enum FurlMenu {
    static func make(model: FurlModel) -> NSMenu {
        let menu = NSMenu()
        let state = model.menuBar.state
        menu.addItem(
            menuItem(
                state.hiddenShown
                    ? String(localized: "Hide Hidden Items", bundle: .module)
                    : String(localized: "Show Hidden Items", bundle: .module)
            ) { model.toggleHiddenFromUser() })
        menu.addItem(
            menuItem(
                state.alwaysHiddenShown
                    ? String(localized: "Hide Always-Hidden Items", bundle: .module)
                    : String(localized: "Show Always-Hidden Items", bundle: .module)
            ) { model.menuBar.toggle(.alwaysHidden) })
        menu.addItem(
            menuItem(String(localized: "Secondary Bar", bundle: .module)) { model.openSecondaryBar(group: nil) })
        menu.addItem(menuItem(String(localized: "Quick Search…", bundle: .module)) { model.openQuickSearch() })
        let focus = menuItem(String(localized: "Focus Mode", bundle: .module)) {
            Task { await model.toggleFocusMode() }
        }
        focus.state = model.focusModeOn ? .on : .off
        menu.addItem(focus)
        if model.profiles.count > 1 {
            let profiles = NSMenuItem(
                title: String(localized: "Profiles", bundle: .module), action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for profile in model.profiles {
                let item = menuItem(profile.name) { Task { await model.switchProfile(id: profile.id) } }
                item.state = profile.id == model.activeProfile?.id ? .on : .off
                item.image = NSImage(systemSymbolName: profile.symbol, accessibilityDescription: nil)
                submenu.addItem(item)
            }
            profiles.submenu = submenu
            menu.addItem(profiles)
        }
        menu.addItem(.separator())
        if let notice = model.notice {
            let item = menuItem(String(notice.prefix(90))) { model.openSettings(section: .permissions) }
            item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            item.toolTip = notice
            menu.addItem(item)
        }
        if model.recordingPaused, let active = model.activeProfile {
            menu.addItem(
                menuItem(String(localized: "Restore \(active.name)", bundle: .module)) {
                    Task { await model.switchProfile(id: active.id) }
                })
        }
        let settings = menuItem(String(localized: "Settings…", bundle: .module)) { model.openSettings() }
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let quit = menuItem(String(localized: "Quit Furl", bundle: .module)) { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        return menu
    }
}

/// Menu items that run closures: one shared target, the closure kept in the item's represented object.
@MainActor
final class MenuActions: NSObject {
    static let shared = MenuActions()

    final class Handler {
        let run: @MainActor () -> Void

        init(_ run: @escaping @MainActor () -> Void) {
            self.run = run
        }
    }

    @objc func runMenuItem(_ sender: NSMenuItem) {
        (sender.representedObject as? Handler)?.run()
    }
}

@MainActor
func menuItem(_ title: String, handler: @escaping @MainActor () -> Void) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: #selector(MenuActions.runMenuItem(_:)), keyEquivalent: "")
    item.target = MenuActions.shared
    item.representedObject = MenuActions.Handler(handler)
    return item
}

// MARK: - Secondary bar

/// A floating panel under the menu bar with the hidden items (BAR-01 to BAR-04). It never takes focus from the
/// app the user is in, slides down into place and closes on Escape or a click elsewhere.
@MainActor
final class SecondaryBarController {
    private weak var model: FurlModel?
    private var panel: NonActivatingPanel?
    private var monitors: [Any] = []

    init(model: FurlModel) {
        self.model = model
    }

    var isOpen: Bool { panel?.isVisible ?? false }

    func present(group: UUID?) {
        guard let model else { return }
        let panel = self.panel ?? NonActivatingPanel(canBecomeKey: false)
        self.panel = panel
        let view = SecondaryBarView(model: model, group: group) { [weak self] in self?.dismiss() }
        let hosting = NSHostingView(rootView: view)
        panel.contentView = hosting
        let size = hosting.fittingSize
        guard let screen = model.menuBar.screen else { return }
        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        let anchorX = model.menuBar.controlFrames()[.master]?.maxX ?? screen.frame.maxX - 20
        let x = min(max(anchorX - size.width, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
        // Below the menu bar, so also clear of the notch, which is no taller than the menu bar (BAR-10).
        let finalOrigin = NSPoint(x: x, y: screen.frame.maxY - menuBarHeight - 4 - size.height)
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: finalOrigin.y + 16), size: size), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.3, 0.4, 1)
            panel.animator().setFrame(NSRect(origin: finalOrigin, size: size), display: true)
            panel.animator().alphaValue = 1
        }
        watchForDismissal()
    }

    func dismiss() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        panel?.orderOut(nil)
    }

    private func watchForDismissal() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let outside = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
            handler: {
                [weak self] _ in MainActor.assumeIsolated { self?.dismiss() }
            })
        {
            monitors.append(outside)
        }
        if let escape = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown,
            handler: { [weak self] event in
                guard event.keyCode == 53 else { return event }
                self?.dismiss()
                return nil
            })
        {
            monitors.append(escape)
        }
        // The bar never takes keyboard focus, so Escape usually goes to another app; macOS shares that key press
        // with Furl only when it has Accessibility access.
        if let escapeElsewhere = NSEvent.addGlobalMonitorForEvents(
            matching: .keyDown,
            handler: { [weak self] event in
                guard event.keyCode == 53 else { return }
                MainActor.assumeIsolated { self?.dismiss() }
            })
        {
            monitors.append(escapeElsewhere)
        }
    }
}

/// A borderless panel that floats above other windows without making Furl the active app.
final class NonActivatingPanel: NSPanel {
    private let allowsKey: Bool

    init(canBecomeKey: Bool) {
        allowsKey = canBecomeKey
        super.init(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered,
            defer: true)
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

struct SecondaryBarView: View {
    let model: FurlModel
    let group: UUID?
    let close: () -> Void

    private var shown: [MenuBarItem] {
        if let group, let members = model.layout.groups.first(where: { $0.id == group })?.itemIDs {
            return members.compactMap { id in model.items.first { $0.id == id } }
        }
        let hidden = Set(model.arrangement.hidden + model.arrangement.alwaysHidden)
        return model.items.filter { hidden.contains($0.id) }
    }

    var body: some View {
        HStack(spacing: 2) {
            if shown.isEmpty {
                Text("No hidden items", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }
            ForEach(shown) { item in
                Button {
                    close()
                    Task { await model.click(item) }
                } label: {
                    ItemIcon(item: item, data: model.images[item.id], height: 18)
                        .frame(minWidth: 24, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.title)
                .accessibilityLabel(Text(verbatim: item.title))
                .contextMenu {
                    Button {
                        close()
                        Task { await model.click(item) }
                    } label: {
                        Text("Click", bundle: .module)
                    }
                    Button {
                        close()
                        Task { await model.click(item, rightButton: true) }
                    } label: {
                        Text("Right-Click", bundle: .module)
                    }
                }
            }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator))
        .fixedSize()
    }
}

/// An item's picture when Furl could capture it, else its app's icon.
struct ItemIcon: View {
    let item: MenuBarItem
    let data: Data?
    var height: CGFloat = 18

    var body: some View {
        if let data, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
        } else {
            Image(nsImage: Self.appIcon(item))
                .resizable()
                .frame(width: height, height: height)
        }
    }

    static func appIcon(_ item: MenuBarItem) -> NSImage {
        NSRunningApplication(processIdentifier: item.ownerPID)?.icon
            ?? NSWorkspace.shared.icon(for: .application)
    }
}

// MARK: - Quick Search

/// What Quick Search shows and which row is chosen (SEARCH-02 to SEARCH-04).
@MainActor
@Observable
final class QuickSearchModel {
    var query = "" {
        didSet { selection = 0 }
    }
    var selection = 0
    private weak var model: FurlModel?

    init(model: FurlModel) {
        self.model = model
    }

    var results: [MenuBarItem] {
        FuzzySearch.rank(model?.items ?? [], query: query, name: \.title)
    }

    func move(_ delta: Int) {
        let count = results.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    func zone(of item: MenuBarItem) -> String {
        Texts.name(of: model?.arrangement.zone(of: item.id) ?? .visible)
    }

    func shortcut(of item: MenuBarItem) -> String? {
        model?.settings.hotKeys.first { $0.action == .clickItem(itemID: item.id) }?.hotKey.displayText
    }

    func image(of item: MenuBarItem) -> Data? { model?.images[item.id] }

    var selectedItem: MenuBarItem? {
        let results = results
        return results.indices.contains(selection) ? results[selection] : nil
    }

    func click(_ item: MenuBarItem, rightButton: Bool) {
        guard let model else { return }
        Task { await model.click(item, rightButton: rightButton) }
    }
}

/// A Spotlight-style panel: type to filter, arrows to move, Return to click, Option-Return to right-click.
@MainActor
final class QuickSearchController: NSObject, NSWindowDelegate {
    private weak var model: FurlModel?
    private var panel: NonActivatingPanel?
    private var search: QuickSearchModel?
    /// The app the user was in; it gets the focus back when the palette closes.
    private var returnTo: NSRunningApplication?

    init(model: FurlModel) {
        self.model = model
    }

    func present() {
        guard let model else { return }
        returnTo = FurlModel.otherFrontmostApp()
        let search = QuickSearchModel(model: model)
        self.search = search
        let panel = self.panel ?? NonActivatingPanel(canBecomeKey: true)
        self.panel = panel
        panel.delegate = self
        panel.contentView = NSHostingView(
            rootView: QuickSearchView(search: search) { [weak self] item, rightButton in
                self?.dismiss()
                if let item { search.click(item, rightButton: rightButton) }
            })
        let size = NSSize(width: 520, height: 340)
        let screen = NSScreen.main ?? NSScreen.screens.first
        if let frame = screen?.visibleFrame {
            panel.setFrame(
                NSRect(
                    x: frame.midX - size.width / 2, y: frame.maxY - frame.height / 4 - size.height, width: size.width,
                    height: size.height),
                display: true)
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        guard panel?.isVisible == true else { return }
        panel?.orderOut(nil)
        returnTo?.activate()
        returnTo = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }
}

struct QuickSearchView: View {
    @Bindable var search: QuickSearchModel
    let finish: (MenuBarItem?, Bool) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(text: $search.query, prompt: Text("Search menu bar items", bundle: .module)) {
                    Text("Search menu bar items", bundle: .module)
                }
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($focused)
                .onKeyPress(.downArrow) {
                    search.move(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    search.move(-1)
                    return .handled
                }
                .onKeyPress(.escape) {
                    finish(nil, false)
                    return .handled
                }
                .onKeyPress(keys: [.return]) { press in
                    finish(search.selectedItem, press.modifiers.contains(.option))
                    return .handled
                }
            }
            .padding(14)
            Divider()
            let results = search.results
            if results.isEmpty {
                Text("No items match.", bundle: .module)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List(Array(results.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 10) {
                            ItemIcon(item: item, data: search.image(of: item), height: 18)
                                .frame(width: 28)
                            Text(verbatim: item.title).lineLimit(1)
                            Spacer()
                            if let shortcut = search.shortcut(of: item) {
                                Text(verbatim: shortcut).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Text(verbatim: search.zone(of: item)).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                        .listRowBackground(
                            index == search.selection ? Color.accentColor.opacity(0.25) : Color.clear
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { finish(item, false) }
                        .id(item.id)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onChange(of: search.selection) { _, selection in
                        if results.indices.contains(selection) { proxy.scrollTo(results[selection].id) }
                    }
                }
            }
            Divider()
            HStack(spacing: 14) {
                Text("↑↓ to choose · Return to click · ⌥Return to right-click · Esc to close", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        }
        .frame(width: 520, height: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
        .onAppear { focused = true }
    }
}
