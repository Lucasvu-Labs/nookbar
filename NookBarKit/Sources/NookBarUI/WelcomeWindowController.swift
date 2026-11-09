import AppKit
import NookBarCore
import SwiftUI

/// The welcome window (ONB-01 to ONB-03): SwiftUI in an AppKit window, as Settings is. Closing it with its button or
/// ⌘W finishes the welcome; quitting NookBar closes no window, so the next launch opens it again at its step.
public final class WelcomeWindowController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 600, height: 480)

    private let model: WelcomeModel
    private let icon: NSImage?
    private let present: @MainActor (NSWindow) -> Void
    private(set) var window: NSWindow?
    /// Whether the window is open, from `show(at:)` until it closes.
    public private(set) var isShowing = false

    /// `icon` is the menu bar icon the first step points to. `present` brings the window forward: by default it
    /// activates NookBar and makes the window key, as Settings does; tests pass their own.
    public init(
        model: WelcomeModel, icon: NSImage?,
        present: @escaping @MainActor (NSWindow) -> Void = WelcomeWindowController.bringForward
    ) {
        self.model = model
        self.icon = icon
        self.present = present
        super.init()
        model.onFinish = { [weak self] in self?.window?.close() }
    }

    public static func bringForward(_ window: NSWindow) {
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The step the window shows.
    public var step: WelcomeStep {
        model.step
    }

    /// Shows the welcome window at `step`; a window already open comes forward at the step it shows (ONB-03).
    public func show(at step: WelcomeStep) {
        if !isShowing {
            model.show(step)
        }
        model.permissions.refresh()
        model.loginItem.refresh()
        let window = self.window ?? makeWindow()
        isShowing = true
        present(window)
        reportVisibility()
    }

    func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: WelcomeView(model: model, icon: icon))
        content.sizingOptions = []
        let window = NSWindow(contentViewController: content)
        window.title = String(localized: "Welcome to NookBar", bundle: .module)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(Self.size)
        window.center()
        window.delegate = self
        self.window = window
        return window
    }

    /// The user closed the window with its close button or ⌘W, which finishes the welcome (ONB-02). Done, Skip and
    /// Open Settings close it with `close()`, which does not come here.
    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        model.closedByUser()
        return true
    }

    public func windowWillClose(_ notification: Notification) {
        isShowing = false
        model.windowVisibilityChanged(false)
    }

    /// Shown, minimized, covered or on another Space: the model reads Accessibility every second only while the window
    /// is on screen at its permissions step (HIDE-30).
    public func windowDidChangeOcclusionState(_ notification: Notification) {
        reportVisibility()
    }

    private func reportVisibility() {
        guard let window else { return }
        model.windowVisibilityChanged(window.isVisible && window.occlusionState.contains(.visible))
    }
}

/// The four steps (ONB-01), each with Skip.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    let icon: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "Step \(model.step.number) of \(WelcomeStep.allCases.count)", bundle: .module))
                .font(.callout)
                .foregroundStyle(.secondary)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            HStack {
                Button(String(localized: "Skip", bundle: .module)) { model.finish() }
                Spacer()
                if model.step.previous != nil {
                    Button(String(localized: "Back", bundle: .module)) { model.back() }
                }
                Button(model.primaryTitle) { model.next() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: WelcomeWindowController.size.width, height: WelcomeWindowController.size.height)
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .about:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    Text("NookBar keeps your menu bar tidy.", bundle: .module)
                        .font(.title2.bold())
                }
                Text("NookBar lives in the menu bar, near its right end. Look for this icon:", bundle: .module)
                    .fixedSize(horizontal: false, vertical: true)
                if let icon {
                    Image(nsImage: icon)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel(Text(verbatim: "NookBar"))
                }
                Text("Click it for Settings… and Quit NookBar.", bundle: .module)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .permissions:
            VStack(alignment: .leading, spacing: 12) {
                Text("Permissions", bundle: .module).font(.title2.bold())
                Text(
                    "NookBar asks only when you press Allow…, and its menu and Settings work without these permissions.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                ForEach(model.permissions.welcomePermissions, id: \.self) { permission in
                    PermissionRow(model: model.permissions, permission: permission)
                }
            }
        case .openAtLogin:
            VStack(alignment: .leading, spacing: 12) {
                Text("Open at login", bundle: .module).font(.title2.bold())
                Text(
                    "NookBar can open each time you log in. You can change this later in Settings › General.",
                    bundle: .module
                )
                .fixedSize(horizontal: false, vertical: true)
                LoginItemControls(model: model.loginItem)
            }
        case .settings:
            VStack(alignment: .leading, spacing: 12) {
                Text("Settings", bundle: .module).font(.title2.bold())
                Text(
                    "Right-click NookBar's icon in the menu bar, or click it while holding Control, and choose Settings…, or press ⌘, while NookBar is in front. A plain click on the icon shows or hides your hidden items. Settings › About › Show Welcome brings this window back.",
                    bundle: .module
                )
                .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Open Settings", bundle: .module)) { model.openSettings() }
            }
        }
    }
}
