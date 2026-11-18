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

    @Test("the first Allow… asks macOS once, remembers the ask, opens System Settings and asks for the helper (R1.a)")
    func firstAllowAsks() {
        let store = FakeSettingsStore()
        let requester = FakePermissionRequester()
        let systemSettings = FakeSystemSettings()
        let model = PermissionsModel.fake(store: store, requester: requester, systemSettings: systemSettings)
        model.refresh()
        model.allow(.accessibility)
        #expect(requester.requests == [.accessibility])
        #expect(systemSettings.opened == [.accessibility])
        #expect(store.settings.permissions[.accessibility].asked)
        #expect(!store.settings.permissions[.screenRecording].asked)
        #expect(model.state(of: .accessibility) == .denied)
        #expect(model.helper == .accessibility)
    }

    @Test("every Allow… asks macOS again and opens System Settings, after an ask and once revoked (R1.b)")
    func everyAllowAsksAgain() {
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
        model.allow(.accessibility)
        model.allow(.screenRecording)
        #expect(requester.requests == [.accessibility, .screenRecording, .accessibility, .screenRecording])
        #expect(systemSettings.opened == [.accessibility, .screenRecording, .accessibility, .screenRecording])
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

/// Accessibility from NookBar's own check and NookBarScanner's answer (SCAN-06, PERM-03), and the reads every second
/// while a window shows it as not allowed (HIDE-30).
@Suite("Accessibility with NookBarScanner")
struct ScannerAccessibilityTests {
    /// Waits up to `seconds` for `condition`, checking every 10 ms.
    private func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
        while ContinuousClock.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func model(
        store: FakeSettingsStore = FakeSettingsStore(), checker: FakePermissionChecker,
        requester: FakePermissionRequester = FakePermissionRequester(),
        systemSettings: FakeSystemSettings = FakeSystemSettings(), interval: Duration = .milliseconds(20)
    ) -> PermissionsModel {
        PermissionsModel(
            checker: checker, requester: requester, systemSettings: systemSettings, store: store,
            watchInterval: interval)
    }

    @Test("NookBar reads again every second while a window shows Accessibility as not allowed")
    func interval() {
        #expect(PermissionsModel.watchInterval == .seconds(1))
    }

    @Test(
        "the app's check granted but NookBarScanner not trusted: not allowed, naming NookBarScanner; Allow… asks and opens System Settings, with no helper (R3.d)"
    )
    func scannerNotTrusted() {
        let checker = FakePermissionChecker(granted: [.accessibility])
        let requester = FakePermissionRequester()
        let systemSettings = FakeSystemSettings()
        let model = model(checker: checker, requester: requester, systemSettings: systemSettings)
        model.refresh()
        #expect(model.state(of: .accessibility) == .granted)
        model.noteScanner(trusted: false)
        #expect(model.state(of: .accessibility) == .revoked)
        #expect(model.scannerLacksAccessibility)
        #expect(model.scannerTrust == .notTrusted)
        #expect(model.offersAllow(.accessibility))
        model.allow(.accessibility)
        #expect(requester.requests == [.accessibility])
        #expect(systemSettings.opened == [.accessibility])
        #expect(model.helper == nil)
        model.openSystemSettings(.accessibility)
        #expect(model.helper == nil)
        #expect(model.scannerLacksAccessibility)
        model.noteScanner(trusted: true)
        #expect(model.state(of: .accessibility) == .granted)
        #expect(!model.scannerLacksAccessibility)
    }

    @Test("before NookBarScanner answers, Accessibility follows NookBar's own check, as in slice 2")
    func noAnswerYet() {
        let model = model(checker: FakePermissionChecker(granted: [.accessibility]))
        model.refresh()
        #expect(model.scannerTrust == .noAnswerYet)
        #expect(model.state(of: .accessibility) == .granted)
    }

    @Test("NookBarScanner's last answer stands while it does not answer", .tags(.negative))
    func lastAnswerStands() {
        let model = model(checker: FakePermissionChecker(granted: [.accessibility]))
        model.refresh()
        model.noteScanner(trusted: false)
        model.refresh()
        #expect(model.state(of: .accessibility) == .revoked)
    }

    @Test(
        "a trusted NookBarScanner does not make Accessibility allowed while NookBar's own check says no",
        .tags(.negative))
    func appCheckRules() {
        let model = model(checker: FakePermissionChecker())
        model.refresh()
        model.noteScanner(trusted: true)
        #expect(model.state(of: .accessibility) == .notDetermined)
    }

    @Test("a change from NookBarScanner's answer is logged like any other")
    func logsTheChange() {
        let model = model(checker: FakePermissionChecker(granted: [.accessibility]))
        var changes: [String] = []
        model.onChange = { permission, state in changes.append("\(permission.rawValue) \(state.rawValue)") }
        model.refresh()
        model.noteScanner(trusted: false)
        #expect(changes == ["accessibility granted", "screen-recording not-determined", "accessibility revoked"])
    }

    @Test("while a window shows it as not allowed, a grant is seen and a scan asked for within 1.5 s")
    func watchSeesTheGrant() async {
        let checker = FakePermissionChecker()
        let model = model(checker: checker)
        var grants = 0
        model.onAccessibilityGranted = { grants += 1 }
        model.refresh()
        model.setWatching(true, for: .settings)
        #expect(model.isWatching)
        checker.granted = [.accessibility]
        #expect(await wait(seconds: 1.5) { grants == 1 })
        #expect(model.state(of: .accessibility) == .granted)
        #expect(await wait(seconds: 0.5) { !model.isWatching })
        #expect(grants == 1)
    }

    @Test("with no window on screen, nothing reads the permissions on a timer", .tags(.negative))
    func noWatchWithoutAWindow() async {
        let checker = FakePermissionChecker()
        let model = model(checker: checker)
        model.refresh()
        let reads = checker.reads
        try? await Task.sleep(for: .milliseconds(200))
        #expect(checker.reads == reads)
        #expect(!model.isWatching)
        model.setWatching(true, for: .settings)
        model.setWatching(false, for: .settings)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(checker.reads <= reads + 1)
        #expect(!model.isWatching)
    }

    @Test("two windows make one watch, which ends when both are gone")
    func twoWindows() {
        let model = model(checker: FakePermissionChecker())
        model.refresh()
        model.setWatching(true, for: .settings)
        model.setWatching(true, for: .welcome)
        model.setWatching(false, for: .settings)
        #expect(model.isWatching)
        model.setWatching(false, for: .welcome)
        #expect(!model.isWatching)
    }

    @Test("a grant seen when NookBar becomes active asks for a scan too, but the first read does not")
    func grantOnRefresh() {
        let checker = FakePermissionChecker()
        let model = model(checker: checker)
        var grants = 0
        model.onAccessibilityGranted = { grants += 1 }
        model.refresh()
        #expect(grants == 0)
        checker.granted = [.accessibility]
        model.refresh()
        #expect(grants == 1)
        model.refresh()
        #expect(grants == 1)
        let granted = self.model(checker: FakePermissionChecker(granted: [.accessibility]))
        var first = 0
        granted.onAccessibilityGranted = { first += 1 }
        granted.refresh()
        #expect(first == 0)
    }

    @Test(
        "coming back to NookBar while its own check reads granted and NookBarScanner last said it is not trusted asks NookBarScanner again; the watch's reads do not"
    )
    func activationAsksScannerAgain() {
        let model = model(checker: FakePermissionChecker(granted: [.accessibility]))
        model.refresh()
        model.noteScanner(trusted: false)
        var asks = 0
        model.onAccessibilityGranted = { asks += 1 }
        model.refreshAfterActivation()
        #expect(asks == 1)
        model.refresh()
        #expect(asks == 1)
        model.noteScanner(trusted: true)
        model.refreshAfterActivation()
        #expect(asks == 1)
    }

    @Test(
        "a grant seen when NookBar becomes active asks NookBarScanner once, whatever it said before", .tags(.negative))
    func activationGrantAsksOnce() {
        let checker = FakePermissionChecker()
        let model = model(checker: checker)
        model.refresh()
        model.noteScanner(trusted: false)
        var asks = 0
        model.onAccessibilityGranted = { asks += 1 }
        checker.granted = [.accessibility]
        model.refreshAfterActivation()
        #expect(asks == 1)
    }
}

@Suite("Status item")
struct StatusItemTests {
    @Test("NookBar's icon carries the accessibility identifier a reading finds it by, and its label")
    func identifier() {
        let button = NSButton()
        StatusItemController.configure(button, image: nil)
        #expect(button.accessibilityIdentifier() == "com.lucasvu-labs.nookbar.icon")
        #expect(button.accessibilityIdentifier() == ControlItem.icon.identifier)
        #expect(button.accessibilityLabel() == "NookBar")
    }
}

extension PermissionsModelTests {
    @Test(
        "with no rule that needs them, Location and Bluetooth read Not needed, unread and with no Allow… (R7.c)",
        .tags(.negative))
    func notNeeded() {
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(checker: checker)
        model.refresh()
        #expect(model.state(of: .location) == .notNeeded)
        #expect(model.state(of: .bluetooth) == .notNeeded)
        #expect(!model.offersAllow(.location))
        #expect(checker.ruleReads == 0)
    }

    @Test("a Wi-Fi rule makes Location needed: Allow… asks macOS once, then opens System Settings (R7.a)")
    func neededAsksOnce() {
        let store = FakeSettingsStore()
        let checker = FakePermissionChecker()
        let requester = FakePermissionRequester()
        let systemSettings = FakeSystemSettings()
        let model = PermissionsModel.fake(
            store: store, checker: checker, requester: requester, systemSettings: systemSettings)
        model.setNeeded([.location])
        #expect(model.state(of: .location) == .notDetermined)
        #expect(model.offersAllow(.location))
        #expect(requester.requests.isEmpty)
        model.allow(.location)
        #expect(requester.requests == [.location])
        #expect(store.settings.permissions[.location].asked)
        checker.answers[.location] = .denied
        model.refresh()
        #expect(model.state(of: .location) == .denied)
        model.allow(.location)
        #expect(requester.requests == [.location])
        #expect(systemSettings.opened == [.location])
        #expect(model.helper == nil)
    }

    @Test("a restricted Location is Restricted, with no Allow…, needed or not (R7.d)", .tags(.negative))
    func restricted() {
        let checker = FakePermissionChecker()
        checker.answers[.location] = .restricted
        let model = PermissionsModel.fake(checker: checker)
        model.setNeeded([.location])
        #expect(model.state(of: .location) == .restricted)
        #expect(!model.offersAllow(.location))
    }

    @Test("a granted Location reads Allowed while Settings is open even with no rule, and counts for the rules")
    func grantedWithoutRule() {
        let checker = FakePermissionChecker(granted: [.location, .accessibility])
        let model = PermissionsModel.fake(checker: checker)
        model.refresh()
        #expect(model.state(of: .location) == .notNeeded)
        model.setSettingsOpen(true)
        #expect(model.state(of: .location) == .granted)
        #expect(model.ruleGrants == [.location, .accessibility])
    }

    @Test("Bluetooth seen granted and denied now is Turned off while a rule needs it (PERM-08)")
    func bluetoothTurnedOff() {
        var settings = NookBarSettings.defaults
        settings.permissions[.bluetooth].seenGranted = true
        let checker = FakePermissionChecker()
        checker.answers[.bluetooth] = .denied
        let model = PermissionsModel.fake(store: FakeSettingsStore(settings), checker: checker)
        model.setNeeded([.bluetooth])
        #expect(model.state(of: .bluetooth) == .revoked)
        #expect(model.offersAllow(.bluetooth))
    }

    @Test(
        "the welcome window offers two permissions, and a granted Location does not make it say Continue",
        .tags(.negative))
    func welcomeKeepsTwo() {
        let model = PermissionsModel.fake(checker: FakePermissionChecker(granted: [.location]))
        model.setSettingsOpen(true)
        #expect(model.welcomePermissions == [.accessibility, .screenRecording])
        #expect(model.state(of: .location) == .granted)
        #expect(!model.anyGranted)
    }
}

/// When `PermissionsModel` asks for the permission helper beside System Settings, when it closes it, and when the rows
/// offer Restart NookBar (R2 to R4, R6 of SPEC-FURL-2026-11-16-001).
@Suite("Permission helper requests")
struct PermissionHelperRequestTests {
    /// Waits up to `seconds` for `condition`, checking every 10 ms.
    private func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now.advanced(by: .milliseconds(Int(seconds * 1000)))
        while ContinuousClock.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    /// The helper's requests and ends as a model reports them.
    private final class Events {
        var requests: [Permission?] = []
        var ends: [String] = []

        init(_ model: PermissionsModel) {
            model.onHelper = { [unowned self] permission in self.requests.append(permission) }
            model.onHelperEnd = { [unowned self] permission, end in
                self.ends.append("\(permission.rawValue) \(end.rawValue)")
            }
        }
    }

    @Test("Open System Settings asks for the helper of a permission NookBar's check does not grant (R3.a)")
    func helperOnOpen() {
        let model = PermissionsModel.fake()
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        #expect(model.helper == .accessibility)
        #expect(events.requests == [.accessibility])
        #expect(events.ends.isEmpty)
    }

    // SPEC-FURL-2026-11-18-007 R1.a changes R3.c of SPEC-FURL-2026-11-16-001, which opened System Settings with no
    // helper: macOS does not tell a running NookBar that its row was removed, so the row may read Allowed wrongly.
    @Test(
        "a row that reads Allowed opens System Settings with the helper read as allowed, Restart NookBar and no ask (R1.a of SPEC-FURL-2026-11-18-007)"
    )
    func helperWhenReadAsAllowed() {
        let systemSettings = FakeSystemSettings()
        let requester = FakePermissionRequester()
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.accessibility]), requester: requester,
            systemSettings: systemSettings, restarter: FakeRestarter(), accessibilityRestarter: FakeRestarter())
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        #expect(systemSettings.opened == [.accessibility])
        #expect(model.helper == .accessibility)
        #expect(model.helperReadsAllowed)
        #expect(
            model.helperContent
                == PermissionHelperContent(permission: .accessibility, offersRestart: true, readsAllowed: true))
        #expect(events.requests == [.accessibility])
        #expect(requester.requests.isEmpty)
    }

    @Test("Screen Recording that reads Allowed gets the helper read as allowed too (R1.b of SPEC-FURL-2026-11-18-007)")
    func screenRecordingReadAsAllowed() {
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.screenRecording]), restarter: FakeRestarter(),
            accessibilityRestarter: FakeRestarter())
        model.refresh()
        model.openSystemSettings(.screenRecording)
        #expect(model.helper == .screenRecording)
        #expect(
            model.helperContent
                == PermissionHelperContent(permission: .screenRecording, offersRestart: true, readsAllowed: true))
    }

    @Test(
        "a permission not allowed gets the usual helper, with no Restart NookBar for Accessibility (R1.c of SPEC-FURL-2026-11-18-007)",
        .tags(.negative))
    func usualHelperWhenNotAllowed() {
        let model = PermissionsModel.fake(restarter: FakeRestarter(), accessibilityRestarter: FakeRestarter())
        model.refresh()
        model.openSystemSettings(.accessibility)
        #expect(model.helper == .accessibility)
        #expect(!model.helperReadsAllowed)
        #expect(model.helperContent == PermissionHelperContent(permission: .accessibility, offersRestart: false))
    }

    @Test(
        "only NookBarScanner not trusted: Open System Settings asks for no helper (R1.d of SPEC-FURL-2026-11-18-007)",
        .tags(.negative))
    func noHelperWhenOnlyScannerDistrusted() {
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.accessibility]), accessibilityRestarter: FakeRestarter())
        let events = Events(model)
        model.refresh()
        model.noteScanner(trusted: false)
        model.openSystemSettings(.accessibility)
        #expect(model.helper == nil)
        #expect(events.requests.isEmpty)
    }

    @Test("reads and Open System Settings never ask macOS, while the helper is asked for (R2.a)", .tags(.negative))
    func noRequestsWithoutAllow() {
        let requester = FakePermissionRequester()
        let model = PermissionsModel.fake(requester: requester)
        for _ in 0..<100 {
            model.refresh()
        }
        model.openSystemSettings(.accessibility)
        model.openSystemSettings(.screenRecording)
        model.refreshAfterActivation()
        #expect(requester.requests.isEmpty)
        #expect(model.helper == .screenRecording)
    }

    @Test("Location and Bluetooth never get the helper (U2)", .tags(.negative))
    func noHelperForRules() {
        let model = PermissionsModel.fake()
        let events = Events(model)
        model.setNeeded([.location, .bluetooth])
        model.openSystemSettings(.location)
        model.openSystemSettings(.bluetooth)
        #expect(model.helper == nil)
        #expect(events.requests.isEmpty)
    }

    @Test("the helper closes once NookBar's own check grants its permission, before NookBarScanner answers (R4.a)")
    func closesOnGrant() {
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(checker: checker)
        let events = Events(model)
        model.refresh()
        model.noteScanner(trusted: false)
        model.allow(.accessibility)
        #expect(model.helper == .accessibility)
        checker.granted = [.accessibility]
        model.refresh()
        #expect(model.helper == nil)
        #expect(events.requests == [.accessibility, nil])
        #expect(events.ends == ["accessibility allowed"])
        #expect(model.scannerLacksAccessibility)
    }

    @Test("while the helper is asked for, NookBar reads every interval and sees the grant (R4.a)")
    func watchesWhileAskedFor() async {
        let checker = FakePermissionChecker(granted: [.accessibility])
        let model = PermissionsModel(
            checker: checker, requester: FakePermissionRequester(), systemSettings: FakeSystemSettings(),
            store: FakeSettingsStore(), watchInterval: .milliseconds(20))
        model.refresh()
        #expect(!model.isWatching)
        model.openSystemSettings(.screenRecording)
        #expect(model.isWatching)
        checker.granted = [.accessibility, .screenRecording]
        #expect(await wait(seconds: 1.5) { model.helper == nil })
        #expect(!model.isWatching)
    }

    @Test("one helper at a time: asking for another permission's replaces it (R4.b)")
    func oneHelper() {
        let model = PermissionsModel.fake()
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        model.allow(.screenRecording)
        #expect(model.helper == .screenRecording)
        #expect(events.requests == [.accessibility, .screenRecording])
        #expect(events.ends == ["accessibility replaced"])
    }

    @Test("pressing Allow… again asks for the same helper again, with no end in between")
    func sameHelperAgain() {
        let model = PermissionsModel.fake()
        let events = Events(model)
        model.refresh()
        model.allow(.accessibility)
        model.allow(.accessibility)
        #expect(model.helper == .accessibility)
        #expect(events.requests == [.accessibility, .accessibility])
        #expect(events.ends.isEmpty)
    }

    @Test("a closed helper stays closed through reads and activations (R4.d)", .tags(.negative))
    func staysClosed() {
        let model = PermissionsModel.fake()
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        model.closeHelper()
        #expect(model.helper == nil)
        model.refresh()
        model.refreshAfterActivation()
        model.closeHelper(.timedOut)
        #expect(model.helper == nil)
        #expect(events.requests == [.accessibility, nil])
        #expect(events.ends == ["accessibility closed"])
    }

    @Test("Restart NookBar shows for Screen Recording once its pane was opened, until it is allowed (R6.a, R6.b)")
    func restartOffer() {
        let checker = FakePermissionChecker()
        let model = PermissionsModel.fake(checker: checker, restarter: FakeRestarter())
        model.refresh()
        #expect(!model.offersRestart(.screenRecording))
        model.allow(.accessibility)
        #expect(!model.offersRestart(.accessibility))
        model.allow(.screenRecording)
        #expect(model.offersRestart(.screenRecording))
        #expect(!model.offersRestart(.accessibility))
        checker.granted = [.screenRecording]
        model.refresh()
        #expect(!model.offersRestart(.screenRecording))
    }

    @Test("without a restarter, no row offers Restart NookBar", .tags(.negative))
    func noRestarter() {
        let model = PermissionsModel.fake()
        model.refresh()
        model.openSystemSettings(.screenRecording)
        #expect(!model.offersRestart(.screenRecording))
    }

    @Test("Restart NookBar restarts through the restarter (R6.c)")
    func restarts() {
        let restarter = FakeRestarter()
        let model = PermissionsModel.fake(restarter: restarter)
        model.refresh()
        model.allow(.screenRecording)
        model.restart()
        #expect(restarter.restarts == 1)
    }
}

/// The helper asked for while a permission's row reads Allowed (SPEC-FURL-2026-11-18-007): macOS keeps a running
/// NookBar's answer when the row is removed with −, so the helper says how to list NookBar again or to restart it.
@MainActor
@Suite("Permission helper read as allowed")
struct PermissionHelperReadAsAllowedTests {
    /// The helper's requests and ends as a model reports them.
    private final class Events {
        var requests: [Permission?] = []
        var ends: [String] = []

        init(_ model: PermissionsModel) {
            model.onHelper = { [unowned self] permission in self.requests.append(permission) }
            model.onHelperEnd = { [unowned self] permission, end in
                self.ends.append("\(permission.rawValue) \(end.rawValue)")
            }
        }
    }

    @Test("it stays while NookBar's own check keeps allowing the permission (R2.a)")
    func staysWhileAllowed() {
        let model = PermissionsModel.fake(checker: FakePermissionChecker(granted: [.accessibility]))
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        for _ in 0..<3 {
            model.refresh()
        }
        #expect(model.helper == .accessibility)
        #expect(model.helperReadsAllowed)
        #expect(events.ends.isEmpty)
    }

    @Test(
        "once NookBar's own check reads it not allowed, it turns into the usual helper, which closes on the grant (R2.b)"
    )
    func turnsUsual() {
        let checker = FakePermissionChecker(granted: [.accessibility])
        let model = PermissionsModel.fake(checker: checker, accessibilityRestarter: FakeRestarter())
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        checker.granted = []
        model.refresh()
        #expect(model.helper == .accessibility)
        #expect(!model.helperReadsAllowed)
        #expect(model.helperContent == PermissionHelperContent(permission: .accessibility, offersRestart: false))
        #expect(events.requests == [.accessibility, .accessibility])
        #expect(events.ends.isEmpty)
        checker.granted = [.accessibility]
        model.refresh()
        #expect(model.helper == nil)
        #expect(events.ends == ["accessibility allowed"])
    }

    @Test("closed, it stays closed through reads and activations (R2.c)", .tags(.negative))
    func staysClosed() {
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.screenRecording]), restarter: FakeRestarter())
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.screenRecording)
        model.closeHelper()
        model.refresh()
        model.refreshAfterActivation()
        #expect(model.helper == nil)
        #expect(!model.helperReadsAllowed)
        #expect(events.requests == [.screenRecording, nil])
        #expect(events.ends == ["screen-recording closed"])
    }

    @Test("NookBarScanner saying it is not trusted leaves it asked for (R2.d)", .tags(.negative))
    func staysOnScannerDistrust() {
        let model = PermissionsModel.fake(checker: FakePermissionChecker(granted: [.accessibility]))
        let events = Events(model)
        model.refresh()
        model.openSystemSettings(.accessibility)
        model.noteScanner(trusted: false)
        #expect(model.helper == .accessibility)
        #expect(model.helperReadsAllowed)
        #expect(events.ends.isEmpty)
    }

    @Test("its Restart NookBar restarts through the restarter of its own permission (R3.a, R3.b)")
    func restartsForItsPermission() {
        let screenRecording = FakeRestarter()
        let accessibility = FakeRestarter()
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.accessibility, .screenRecording]), restarter: screenRecording,
            accessibilityRestarter: accessibility)
        model.refresh()
        model.openSystemSettings(.accessibility)
        model.restartFromHelper()
        #expect(accessibility.restarts == 1)
        #expect(screenRecording.restarts == 0)
        model.openSystemSettings(.screenRecording)
        model.restartFromHelper()
        #expect(screenRecording.restarts == 1)
        #expect(accessibility.restarts == 1)
    }

    @Test("the Accessibility row never offers Restart NookBar, helper or not (R3.d)", .tags(.negative))
    func noRowRestart() {
        let model = PermissionsModel.fake(
            checker: FakePermissionChecker(granted: [.accessibility]), restarter: FakeRestarter(),
            accessibilityRestarter: FakeRestarter())
        model.refresh()
        model.openSystemSettings(.accessibility)
        #expect(!model.offersRestart(.accessibility))
        #expect(!model.offersRestart(.screenRecording))
    }
}
