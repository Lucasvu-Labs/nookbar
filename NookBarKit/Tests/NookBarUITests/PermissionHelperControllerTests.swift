import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// The permission helper's controller (R4, R5, R7 of SPEC-FURL-2026-11-16-001), with System Settings, the panel and the
/// clock faked: each test makes the controller look by hand.
@MainActor
@Suite("Permission helper")
struct PermissionHelperControllerTests {
    /// System Settings as a test sets it, counting the reads.
    final class FakeLocator: SystemSettingsLocating {
        var presence = SystemSettingsPresence.notRunning
        var reads = 0

        func systemSettingsPresence() -> SystemSettingsPresence {
            reads += 1
            return presence
        }
    }

    /// A panel that records what it is asked to do.
    final class FakePresenter: PermissionHelperPresenting {
        var size: (width: Double, height: Double) = (340, 200)
        var onClose: (() -> Void)?
        var onRestart: (() -> Void)?
        var contents: [PermissionHelperContent] = []
        var frames: [ScreenRect] = []
        var isShown = false

        func setContent(_ content: PermissionHelperContent) {
            contents.append(content)
        }

        func show(at frame: ScreenRect) {
            frames.append(frame)
            isShown = true
        }

        func hide() {
            isShown = false
        }
    }

    /// A clock moved by hand.
    final class HandClock {
        var time = ContinuousClock.now

        func advance(_ duration: Duration) {
            time = time.advanced(by: duration)
        }
    }

    /// A model, the controller and its fakes; the loop's interval is an hour, so only `look()` makes it look.
    final class Rig {
        static let display = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 1920, height: 1050))
        static let window = ScreenRect(x: 100, y: 400, width: 680, height: 500)
        static let front = SystemSettingsPresence(isRunning: true, isFrontmost: true, window: window)
        static let behind = SystemSettingsPresence(isRunning: true, isFrontmost: false, window: window)

        let checker = FakePermissionChecker()
        let locator = FakeLocator()
        let presenter = FakePresenter()
        let clock = HandClock()
        let restarter = FakeRestarter()
        let accessibilityRestarter = FakeRestarter()
        let model: PermissionsModel
        let controller: PermissionHelperController
        var shown: [Permission] = []
        var ends: [String] = []

        init() {
            let clock = clock
            model = PermissionsModel.fake(
                checker: checker, restarter: restarter, accessibilityRestarter: accessibilityRestarter)
            controller = PermissionHelperController(
                model: model, locator: locator, displays: { [Rig.display] }, presenter: presenter,
                interval: .seconds(3600), now: { clock.time })
            controller.onShown = { [unowned self] permission in shown.append(permission) }
            model.onHelperEnd = { [unowned self] permission, end in
                ends.append("\(permission.rawValue) \(end.rawValue)")
            }
            model.refresh()
        }

        /// Moves the clock by `seconds`, then looks at System Settings once.
        func look(after seconds: Double = 0) {
            clock.advance(.milliseconds(Int(seconds * 1000)))
            controller.tick()
        }
    }

    @Test("beside System Settings' window while System Settings is in front (R5.a)")
    func showsBeside() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.allow(.accessibility)
        #expect(rig.presenter.isShown)
        #expect(rig.presenter.frames == [ScreenRect(x: 792, y: 700, width: 340, height: 200)])
        #expect(rig.presenter.contents == [PermissionHelperContent(permission: .accessibility, offersRestart: false)])
        #expect(rig.shown == [.accessibility])
        #expect(rig.controller.isLooking)
    }

    @Test(
        "hidden, not closed, while another app is in front, and back when System Settings is (R5.c)", .tags(.negative))
    func hidesBehindOtherApps() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.openSystemSettings(.accessibility)
        rig.locator.presence = Rig.behind
        rig.look(after: 0.5)
        #expect(!rig.presenter.isShown)
        #expect(rig.model.helper == .accessibility)
        rig.locator.presence = Rig.front
        rig.look(after: 0.5)
        #expect(rig.presenter.isShown)
        #expect(rig.shown == [.accessibility])
        #expect(rig.ends.isEmpty)
    }

    @Test("it follows System Settings' window at the next look (R5.d)")
    func followsTheWindow() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.openSystemSettings(.accessibility)
        rig.locator.presence.window = ScreenRect(x: 300, y: 400, width: 680, height: 500)
        rig.look(after: 0.5)
        #expect(rig.presenter.frames.last == ScreenRect(x: 992, y: 700, width: 340, height: 200))
    }

    @Test("it waits for System Settings to start, and closes once it quits (R4.c)")
    func waitsThenClosesOnQuit() {
        let rig = Rig()
        rig.model.openSystemSettings(.accessibility)
        rig.look(after: 3)
        #expect(rig.model.helper == .accessibility)
        #expect(!rig.presenter.isShown)
        rig.locator.presence = Rig.front
        rig.look(after: 0.5)
        #expect(rig.presenter.isShown)
        rig.look(after: 60)
        #expect(rig.model.helper == .accessibility)
        rig.locator.presence = .notRunning
        rig.look(after: 0.5)
        #expect(rig.model.helper == nil)
        #expect(!rig.presenter.isShown)
        #expect(rig.ends == ["accessibility no-system-settings"])
        #expect(!rig.controller.isLooking)
    }

    @Test("System Settings that has not started 5 s after the request closes the helper", .tags(.negative))
    func neverStarted() {
        let rig = Rig()
        rig.model.openSystemSettings(.screenRecording)
        rig.look(after: 4.9)
        #expect(rig.model.helper == .screenRecording)
        rig.look(after: 0.1)
        #expect(rig.model.helper == nil)
        #expect(rig.ends == ["screen-recording no-system-settings"])
        #expect(rig.shown.isEmpty)
    }

    @Test(
        "after 10 minutes with System Settings behind other apps, it closes and stops looking (R4.e)", .tags(.negative))
    func givesUp() {
        let rig = Rig()
        rig.locator.presence = Rig.behind
        rig.model.openSystemSettings(.accessibility)
        rig.look(after: 599)
        #expect(rig.model.helper == .accessibility)
        rig.look(after: 1)
        #expect(rig.model.helper == nil)
        #expect(rig.ends == ["accessibility timed-out"])
        #expect(!rig.controller.isLooking)
        let reads = rig.locator.reads
        rig.look(after: 0.5)
        #expect(rig.locator.reads == reads)
    }

    @Test("the close button closes it (R4)")
    func closeButton() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.openSystemSettings(.accessibility)
        rig.presenter.onClose?()
        #expect(rig.model.helper == nil)
        #expect(!rig.presenter.isShown)
        #expect(rig.ends == ["accessibility closed"])
        #expect(!rig.controller.isLooking)
    }

    @Test("it closes once NookBar's own check allows its permission (R4.a)")
    func closesWhenAllowed() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.allow(.accessibility)
        rig.checker.granted = [.accessibility]
        rig.model.refresh()
        #expect(rig.model.helper == nil)
        #expect(!rig.presenter.isShown)
        #expect(rig.ends == ["accessibility allowed"])
    }

    @Test("another permission's request replaces it, and each request shows once (R4.b, R7)")
    func replaced() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.allow(.accessibility)
        rig.model.allow(.screenRecording)
        #expect(rig.model.helper == .screenRecording)
        #expect(rig.presenter.contents.map(\.permission) == [.accessibility, .screenRecording])
        #expect(rig.ends == ["accessibility replaced"])
        #expect(rig.shown == [.accessibility, .screenRecording])
        #expect(rig.presenter.isShown)
    }

    @Test("Screen Recording's helper offers Restart NookBar, which restarts (R6.a, R6.c)")
    func restart() {
        let rig = Rig()
        rig.locator.presence = Rig.front
        rig.model.allow(.screenRecording)
        #expect(rig.presenter.contents == [PermissionHelperContent(permission: .screenRecording, offersRestart: true)])
        rig.presenter.onRestart?()
        #expect(rig.restarter.restarts == 1)
    }

    @Test(
        "asked for while the row reads Allowed, it shows that form beside System Settings, stays while allowed and restarts for its permission (R1.a, R2.a, R3.a of SPEC-FURL-2026-11-18-007)"
    )
    func readAsAllowed() {
        let rig = Rig()
        rig.checker.granted = [.accessibility]
        rig.model.refresh()
        rig.locator.presence = Rig.front
        rig.model.openSystemSettings(.accessibility)
        #expect(
            rig.presenter.contents == [
                PermissionHelperContent(permission: .accessibility, offersRestart: true, readsAllowed: true)
            ])
        #expect(rig.presenter.isShown)
        rig.model.refresh()
        rig.look(after: 0.5)
        #expect(rig.model.helper == .accessibility)
        #expect(rig.presenter.isShown)
        #expect(rig.ends.isEmpty)
        #expect(rig.shown == [.accessibility])
        rig.presenter.onRestart?()
        #expect(rig.accessibilityRestarter.restarts == 1)
        #expect(rig.restarter.restarts == 0)
    }

    @Test("with no request, it never looks at System Settings", .tags(.negative))
    func idle() {
        let rig = Rig()
        rig.look(after: 0.5)
        rig.model.refresh()
        #expect(!rig.controller.isLooking)
        #expect(rig.locator.reads == 0)
        #expect(!rig.presenter.isShown)
    }
}
