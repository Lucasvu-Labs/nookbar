import NookBarCore

/// What the permission helper shows (R3, R6 of SPEC-FURL-2026-11-16-001; R1 of SPEC-FURL-2026-11-18-007).
public struct PermissionHelperContent: Equatable, Sendable {
    public var permission: Permission
    /// Whether it offers Restart NookBar, as Screen Recording's row does (R6), or as the helper does when it was asked
    /// for while the permission's row read Allowed.
    public var offersRestart: Bool
    /// Whether the helper was asked for while the permission's row read Allowed: macOS does not tell a running NookBar
    /// that its row was removed, so it says how to list NookBar again or to restart it (PERM-11).
    public var readsAllowed: Bool

    public init(permission: Permission, offersRestart: Bool, readsAllowed: Bool = false) {
        self.permission = permission
        self.offersRestart = offersRestart
        self.readsAllowed = readsAllowed
    }
}

/// The helper's window, which tests replace (R3, R5).
@MainActor
public protocol PermissionHelperPresenting: AnyObject {
    /// The panel's size for what it shows now, title bar included, in points.
    var size: (width: Double, height: Double) { get }
    /// Called when the user presses the close button.
    var onClose: (() -> Void)? { get set }
    /// Called when the user presses Restart NookBar.
    var onRestart: (() -> Void)? { get set }
    func setContent(_ content: PermissionHelperContent)
    /// Shows the panel at `frame`, in AppKit's screen coordinates, without making NookBar active.
    func show(at frame: ScreenRect)
    func hide()
}

/// NookBar's permission helper beside System Settings (PERM-11, R3 to R5 and R7 of SPEC-FURL-2026-11-16-001). While
/// `PermissionsModel` asks for it, the controller looks at System Settings every `interval`: it shows the panel beside
/// System Settings' window while System Settings is the frontmost app, hides it otherwise, and ends the request when
/// System Settings quits or has not started `launchGrace` after it, or stayed behind other apps for `idleLimit`. With
/// no request it looks at nothing.
@MainActor
public final class PermissionHelperController {
    /// How often the controller looks at System Settings while the helper is asked for (R5: it follows the window
    /// within 1 s).
    public static let interval: Duration = .milliseconds(500)
    /// How long System Settings may take to start after the request (R4).
    public static let launchGrace: Duration = .seconds(5)
    /// How long System Settings may stay behind other apps before the helper gives up (R4.e).
    public static let idleLimit: Duration = .seconds(600)

    /// Called the first time the panel shows for a request, for the log (R7).
    public var onShown: ((Permission) -> Void)?

    private let model: PermissionsModel
    private let locator: any SystemSettingsLocating
    private let displays: () -> [DisplayMetrics]
    private let presenter: any PermissionHelperPresenting
    private let interval: Duration
    private let now: () -> ContinuousClock.Instant

    /// The permission of the request, nil while there is none.
    private var permission: Permission?
    private var requestedAt: ContinuousClock.Instant
    /// When System Settings was last the frontmost app, or the request's time.
    private var lastInFront: ContinuousClock.Instant
    /// Whether System Settings ran since the request, after which its quitting ends the request (R4.c).
    private var seenRunning = false
    /// Whether the panel showed for this request, which the log says once (R7).
    private var shown = false
    private var loop: Task<Void, Never>?

    public init(
        model: PermissionsModel, locator: any SystemSettingsLocating, displays: @escaping () -> [DisplayMetrics],
        presenter: any PermissionHelperPresenting, interval: Duration = PermissionHelperController.interval,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.model = model
        self.locator = locator
        self.displays = displays
        self.presenter = presenter
        self.interval = interval
        self.now = now
        requestedAt = now()
        lastInFront = requestedAt
        presenter.onClose = { [weak model] in model?.closeHelper(.closed) }
        presenter.onRestart = { [weak model] in model?.restartFromHelper() }
        model.onHelper = { [weak self] permission in self?.follow(permission) }
    }

    /// Whether the controller looks at System Settings now.
    public var isLooking: Bool {
        loop != nil
    }

    /// Takes the model's request: a permission starts it over, nil ends it.
    private func follow(_ permission: Permission?) {
        guard let permission else {
            self.permission = nil
            loop?.cancel()
            loop = nil
            presenter.hide()
            return
        }
        self.permission = permission
        requestedAt = now()
        lastInFront = requestedAt
        seenRunning = false
        shown = false
        presenter.setContent(
            model.helperContent
                ?? PermissionHelperContent(permission: permission, offersRestart: model.offersRestart(permission)))
        if loop == nil {
            startLooking()
        }
        tick()
    }

    private func startLooking() {
        let interval = interval
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                // On the main actor, as `PermissionsModel`'s watch does after its awaits; the loop ends with the
                // controller.
                let alive = await MainActor.run { () -> Bool in
                    guard let self else { return false }
                    self.tick()
                    return true
                }
                guard alive else { return }
            }
        }
    }

    /// One look at System Settings (R4, R5): ends the request when System Settings is gone or stayed behind, and shows
    /// the panel beside its window while it is in front.
    func tick() {
        guard let permission else { return }
        let presence = locator.systemSettingsPresence()
        let time = now()
        if presence.isRunning {
            seenRunning = true
        } else if seenRunning || time - requestedAt >= Self.launchGrace {
            model.closeHelper(.noSystemSettings)
            return
        }
        if presence.isFrontmost {
            lastInFront = time
        } else if time - lastInFront >= Self.idleLimit {
            model.closeHelper(.timedOut)
            return
        }
        guard presence.isFrontmost, let window = presence.window else {
            presenter.hide()
            return
        }
        let size = presenter.size
        presenter.show(
            at: PermissionHelperPlacement.frame(
                width: size.width, height: size.height, beside: window, displays: displays()))
        if !shown {
            shown = true
            onShown?(permission)
        }
    }
}
