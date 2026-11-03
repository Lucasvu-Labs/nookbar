import AppKit
import SwiftUI

/// The Settings window: SwiftUI inside an AppKit window, because NookBar starts from `AppDelegate.main()` rather than a
/// SwiftUI `App`, so that the single-copy check runs before anything else (ADR-WS-2026-10-23-001).
public final class SettingsWindowController {
    /// A grouped Form scrolls and has no height of its own, so the window gets its size here, not from the content.
    static let contentSize = NSSize(width: 460, height: 260)

    private let language: LanguageModel
    private var window: NSWindow?

    public init(language: LanguageModel) {
        self.language = language
    }

    public func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(language: language)))
        window.title = String(localized: "NookBar Settings", bundle: .module)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(Self.contentSize)
        window.center()
        return window
    }
}

struct SettingsView: View {
    let language: LanguageModel

    var body: some View {
        TabView {
            GeneralPane(language: language)
                .tabItem { Label(String(localized: "General", bundle: .module), systemImage: "gearshape") }
        }
        .frame(width: SettingsWindowController.contentSize.width, height: SettingsWindowController.contentSize.height)
    }
}

struct GeneralPane: View {
    @Bindable var language: LanguageModel

    var body: some View {
        Form {
            Picker(
                String(localized: "Language", bundle: .module),
                selection: Binding(get: { language.selection }, set: { language.choose($0) })
            ) {
                ForEach(language.options, id: \.self) { option in
                    Text(language.name(of: option)).tag(option)
                }
            }
            if language.restartIsPending {
                Text("The language changes the next time NookBar starts.", bundle: .module)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Restart Now", bundle: .module)) { language.restartNow() }
            }
        }
        .formStyle(.grouped)
        .alert(
            String(localized: "Restart NookBar to use the new language?", bundle: .module),
            isPresented: $language.isAskingToRestart
        ) {
            Button(String(localized: "Restart Now", bundle: .module)) { language.restartNow() }
            Button(String(localized: "Later", bundle: .module), role: .cancel) { language.restartLater() }
        }
    }
}
