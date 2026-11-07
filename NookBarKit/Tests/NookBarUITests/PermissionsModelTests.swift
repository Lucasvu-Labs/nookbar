import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

@Suite("Settings › Permissions")
struct PermissionsModelTests {
    @Test("a read gives not determined before any ask, granted once macOS grants it, and remembers the grant")
    func reads() {
        let store = FakeSettingsStore()
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(store: store, checker: checker)
        model.refresh()
        #expect(model.state(of: .accessibility) == .notDetermined)
        #expect(model.state(of: .screenRecording) == .notDetermined)
        #expect(store.updates == 0)
        checker.granted = [.accessibility]
        model.refresh()
        #expect(model.state(of: .accessibility) == .granted)
        #expect(store.settings.permissions[.accessibility].seenGranted)
        #expect(!store.settings.permissions[.screenRecording].seenGranted)
        #expect(model.anyGranted)
    }

    @Test("Screen Recording seen granted earlier and off now is revoked", .tags(.negative))
    func revoked() {
        var settings = NookBarSettings.defaults
        settings.permissions[.screenRecording].seenGranted = true
        let model = PermissionsModel.fake(store: FakeSettingsStore(settings))
        model.refresh()
        #expect(model.state(of: .screenRecording) == .revoked)
        #expect(model.state(of: .accessibility) == .notDetermined)
    }

    @Test("the first Allow… asks macOS for that permission once and remembers the ask")
    func firstAllowAsks() {
        let store = FakeSettingsStore()
        let requester = FakePermissionRequester()
        let systemSettings = FakeSystemSettings()
        let model = PermissionsModel.fake(store: store, requester: requester, systemSettings: systemSettings)
        model.refresh()
        model.allow(.accessibility)
        #expect(requester.requests == [.accessibility])
        #expect(systemSettings.opened.isEmpty)
        #expect(store.settings.permissions[.accessibility].asked)
        #expect(!store.settings.permissions[.screenRecording].asked)
        #expect(model.state(of: .accessibility) == .denied)
    }

    @Test("Allow… after an ask, or for a revoked permission, opens System Settings and asks nothing", .tags(.negative))
    func laterAllowOpensSystemSettings() {
        var settings = NookBarSettings.defaults
        settings.permissions[.accessibility].asked = true
        settings.permissions[.screenRecording].seenGranted = true
        let requester = FakePermissionRequester()
        let systemSettings = FakeSystemSettings()
        let model = PermissionsModel.fake(
            store: FakeSettingsStore(settings), requester: requester, systemSettings: systemSettings)
        model.refresh()
        model.allow(.accessibility)
        model.allow(.screenRecording)
        #expect(requester.requests.isEmpty)
        #expect(systemSettings.opened == [.accessibility, .screenRecording])
        #expect(model.pathsShown == [.accessibility, .screenRecording])
    }

    @Test(
        "Allow… shows only while a permission is not granted, and the note only once it was revoked", .tags(.negative))
    func rowConditions() {
        var settings = NookBarSettings.defaults
        settings.permissions[.screenRecording].seenGranted = true
        let model = PermissionsModel.fake(
            store: FakeSettingsStore(settings), checker: FakePermissionChecker(granted: [.accessibility]))
        model.refresh()
        #expect(!model.offersAllow(.accessibility))
        #expect(!model.isTurnedOff(.accessibility))
        #expect(model.offersAllow(.screenRecording))
        #expect(model.isTurnedOff(.screenRecording))
        let fresh = PermissionsModel.fake()
        fresh.refresh()
        #expect(fresh.offersAllow(.accessibility))
        #expect(!fresh.isTurnedOff(.accessibility))
    }

    @Test("Open System Settings opens the pane and shows its path")
    func openSystemSettings() {
        let systemSettings = FakeSystemSettings()
        let model = PermissionsModel.fake(systemSettings: systemSettings)
        #expect(model.pathsShown.isEmpty)
        model.openSystemSettings(.screenRecording)
        #expect(systemSettings.opened == [.screenRecording])
        #expect(model.pathsShown == [.screenRecording])
    }

    @Test("each read reports the states that changed, for the log")
    func reportsChanges() {
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(checker: checker)
        var changes: [String] = []
        model.onChange = { permission, state in changes.append("\(permission.rawValue) \(state.rawValue)") }
        model.refresh()
        model.refresh()
        checker.granted = [.screenRecording]
        model.refresh()
        #expect(
            changes == ["accessibility not-determined", "screen-recording not-determined", "screen-recording granted"])
    }

    @Test("a permission granted while NookBar runs shows as allowed once NookBar becomes active")
    func refreshesOnActivation() {
        let center = NotificationCenter()
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(checker: checker)
        let activation = AppActivation(center: center) { model.refresh() }
        model.refresh()
        #expect(model.state(of: .accessibility) == .notDetermined)
        checker.granted = [.accessibility]
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        #expect(model.state(of: .accessibility) == .granted)
        withExtendedLifetime(activation) {}
    }
}

@Suite("App activation")
struct AppActivationTests {
    @Test("each activation runs the refresh, and none runs once the observer is gone")
    func runsOnActivation() {
        let center = NotificationCenter()
        let runs = Count()
        var activation: AppActivation? = AppActivation(center: center) { runs.value += 1 }
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        #expect(runs.value == 2)
        withExtendedLifetime(activation) {}
        activation = nil
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        #expect(runs.value == 2)
    }
}

/// A count a main-actor closure can change.
private final class Count {
    var value = 0
}
