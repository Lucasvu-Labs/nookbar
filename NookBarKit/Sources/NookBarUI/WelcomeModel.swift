import Foundation
import NookBarCore
import Observation

/// The welcome window (ONB-01 to ONB-03): four steps, each of which can be skipped. It is done once the user presses
/// Done, Skip or Open Settings, or closes the window; until then it remembers the step it shows, where the next launch
/// opens it again.
@Observable
public final class WelcomeModel {
    public private(set) var step: WelcomeStep
    public let permissions: PermissionsModel
    public let loginItem: LoginItemModel
    @ObservationIgnored private var windowVisible = false
    /// Closes the window after Done, Skip or Open Settings; the window controller sets it.
    @ObservationIgnored var onFinish: (() -> Void)?
    /// Opens Settings at General after Open Settings; the composition root sets it (SETT-02).
    @ObservationIgnored public var onOpenSettings: (() -> Void)?

    @ObservationIgnored private let store: any SettingsStoring

    public init(store: any SettingsStoring, permissions: PermissionsModel, loginItem: LoginItemModel) {
        self.store = store
        self.permissions = permissions
        self.loginItem = loginItem
        step = store.settings.welcome.step
    }

    /// Whether the user has finished, skipped or closed the welcome window.
    public var isDone: Bool {
        store.settings.welcome.done
    }

    /// Shows `step`, and remembers it while the welcome is not done; Show Welcome after it is done changes nothing in
    /// `settings.json`, so quitting midway does not bring it back at the next launch (ONB-03).
    public func show(_ step: WelcomeStep) {
        self.step = step
        update { welcome in
            if !welcome.done {
                welcome.step = step
            }
        }
        updateWatch()
    }

    /// Whether the welcome window is on screen: shown, not minimized, not covered. While it shows the permissions
    /// step, NookBar reads Accessibility every second until it is allowed (HIDE-30).
    public func windowVisibilityChanged(_ visible: Bool) {
        windowVisible = visible
        updateWatch()
    }

    private func updateWatch() {
        permissions.setWatching(windowVisible && step == .permissions, for: .welcome)
    }

    /// Continue, or Not Now on the permissions step: the next step, or the end after the last.
    public func next() {
        if let next = step.next {
            show(next)
        } else {
            finish()
        }
    }

    public func back() {
        if let previous = step.previous {
            show(previous)
        }
    }

    /// Skip, and Done on the last step.
    public func finish() {
        update { $0.done = true }
        onFinish?()
    }

    /// Open Settings on the last step.
    public func openSettings() {
        finish()
        onOpenSettings?()
    }

    /// The user closed the window with its close button or ⌘W (ONB-02).
    public func closedByUser() {
        update { $0.done = true }
    }

    /// The main button of the step: Not Now on the permissions step while nothing is granted, Done on the last step.
    public var primaryTitle: String {
        switch step {
        case .settings: String(localized: "Done", bundle: .module)
        case .permissions where !permissions.anyGranted: String(localized: "Not Now", bundle: .module)
        default: String(localized: "Continue", bundle: .module)
        }
    }

    private func update(_ change: (inout WelcomeState) -> Void) {
        var settings = store.settings
        change(&settings.welcome)
        if settings != store.settings {
            store.update(settings)
        }
    }
}
