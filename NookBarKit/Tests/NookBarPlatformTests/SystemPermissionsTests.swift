import Foundation
import NookBarCore
import NookBarPlatform
import ServiceManagement
import Synchronization
import Testing

/// The four macOS calls, counted; nothing here reaches macOS.
@MainActor
private final class CountedCalls {
    var trusted = false
    var screen = false
    var trustChecks = 0
    var trustRequests = 0
    var screenChecks = 0
    var screenRequests = 0
    var location: PermissionAuthorization = .notDetermined
    var bluetooth: PermissionAuthorization = .notDetermined
    var locationChecks = 0
    var locationRequests = 0
    var bluetoothChecks = 0
    var bluetoothRequests = 0
    var changeHandler: (@MainActor () -> Void)?

    var calls: SystemPermissions.Calls {
        SystemPermissions.Calls(
            isTrusted: {
                self.trustChecks += 1; return self.trusted
            },
            askForTrust: {
                self.trustRequests += 1; return self.trusted
            },
            mayRecordScreen: {
                self.screenChecks += 1; return self.screen
            },
            askToRecordScreen: {
                self.screenRequests += 1; return self.screen
            },
            locationStatus: {
                self.locationChecks += 1; return self.location
            },
            askForLocation: { self.locationRequests += 1 },
            bluetoothStatus: {
                self.bluetoothChecks += 1; return self.bluetooth
            },
            askForBluetooth: { self.bluetoothRequests += 1 },
            watchChanges: { self.changeHandler = $0 }
        )
    }
}

@Suite("System permissions")
@MainActor
struct SystemPermissionsTests {
    @Test("Accessibility reads AXIsProcessTrusted and Screen Recording reads the preflight check")
    func reads() {
        let counted = CountedCalls()
        let permissions = SystemPermissions(calls: counted.calls)
        counted.trusted = true
        #expect(permissions.isGranted(.accessibility))
        #expect(!permissions.isGranted(.screenRecording))
        counted.screen = true
        #expect(permissions.isGranted(.screenRecording))
        #expect(counted.trustChecks == 1)
        #expect(counted.screenChecks == 2)
    }

    @Test("reading the states 100 times never asks macOS", .tags(.negative))
    func readsNeverAsk() {
        let counted = CountedCalls()
        let permissions = SystemPermissions(calls: counted.calls)
        for _ in 0..<100 {
            for permission in Permission.allCases {
                _ = permissions.isGranted(permission)
            }
        }
        #expect(counted.trustRequests == 0)
        #expect(counted.screenRequests == 0)
        #expect(counted.locationRequests == 0)
        #expect(counted.bluetoothRequests == 0)
        #expect(counted.trustChecks == 100)
        #expect(counted.screenChecks == 100)
        #expect(counted.locationChecks == 100)
        #expect(counted.bluetoothChecks == 100)
    }

    @Test("a request asks macOS for that permission only")
    func requests() {
        let counted = CountedCalls()
        let permissions = SystemPermissions(calls: counted.calls)
        permissions.request(.accessibility)
        #expect(counted.trustRequests == 1)
        #expect(counted.screenRequests == 0)
        permissions.request(.screenRecording)
        #expect(counted.trustRequests == 1)
        #expect(counted.screenRequests == 1)
        permissions.request(.location)
        permissions.request(.bluetooth)
        #expect(counted.locationRequests == 1)
        #expect(counted.bluetoothRequests == 1)
        #expect(counted.trustRequests == 1 && counted.screenRequests == 1)
    }

    @Test("Location and Bluetooth read macOS's own answer, restricted included (R7, R7.d)")
    func ruleAuthorizations() {
        let counted = CountedCalls()
        let permissions = SystemPermissions(calls: counted.calls)
        counted.location = .restricted
        counted.bluetooth = .granted
        #expect(permissions.authorization(.location) == .restricted)
        #expect(!permissions.isGranted(.location))
        #expect(permissions.authorization(.bluetooth) == .granted)
        #expect(permissions.isGranted(.bluetooth))
        counted.trusted = true
        #expect(permissions.authorization(.accessibility) == .granted)
        #expect(permissions.authorization(.screenRecording) == .notGranted)
    }

    @Test("macOS's change of Location's or Bluetooth's answer reaches onAuthorizationChange (R7.b)")
    func changes() {
        let counted = CountedCalls()
        let permissions = SystemPermissions(calls: counted.calls)
        var changes = 0
        permissions.onAuthorizationChange = { changes += 1 }
        counted.changeHandler?()
        counted.changeHandler?()
        #expect(changes == 2)
    }
}

/// The Automation adapter of `SystemPermissions.swift` over a counted call that reaches nothing (R4 of
/// SPEC-FURL-2026-11-10-006).
@Suite("Automation permission")
struct AutomationPermissionTests {
    final class Counted: Sendable {
        let calls = Mutex<[(String, Bool)]>([])
        let status: Int32

        init(status: Int32) {
            self.status = status
        }

        var determine: SystemPermissions.Automation.Determine {
            { [self] bundle, ask in
                calls.withLock { $0.append((bundle, ask)) }
                return status
            }
        }

        var asks: [Bool] { calls.withLock { $0.map(\.1) } }
        var bundles: [String] { calls.withLock { $0.map(\.0) } }
    }

    @Test("reading Automation 100 times never asks the user (R4.c)", .tags(.negative))
    func readsNeverAsk() {
        let counted = Counted(status: -1744)
        let automation = SystemPermissions.Automation(determine: counted.determine)
        for _ in 0..<100 {
            #expect(automation.automation(of: "com.apple.Music") == .notAsked)
        }
        #expect(counted.asks == Array(repeating: false, count: 100))
        #expect(Set(counted.bundles) == ["com.apple.Music"])
    }

    @Test("only a request asks the user, for that app only (R4.a, R4.c)")
    func requestAsks() {
        let counted = Counted(status: 0)
        let automation = SystemPermissions.Automation(determine: counted.determine)
        #expect(automation.requestAutomation(of: "com.apple.Music") == .granted)
        #expect(counted.asks == [true])
        #expect(counted.bundles == ["com.apple.Music"])
    }

    @Test("each status reads as its state")
    func statuses() {
        for (status, state) in [
            (Int32(0), AutomationState.granted), (-1743, .denied), (-1744, .notAsked), (-600, .notRunning),
            (-1712, .unknown(-1712)),
        ] {
            let automation = SystemPermissions.Automation(determine: Counted(status: status).determine)
            #expect(automation.automation(of: "com.apple.Music") == state)
        }
    }
}

@Suite("System Settings panes")
@MainActor
struct SystemSettingsPanesTests {
    @Test("Open System Settings opens the permission's Privacy & Security pane")
    func opensThePane() {
        var opened: [String] = []
        let panes = SystemSettingsPanes {
            opened.append($0.absoluteString); return true
        }
        panes.openPane(for: .screenRecording)
        panes.openPane(for: .accessibility)
        #expect(
            opened == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            ])
    }

    @Test("Location's and Bluetooth's panes, and Focus, open at their own anchors (R7, R10.a)")
    func ruleAnchors() {
        var opened: [String] = []
        let panes = SystemSettingsPanes {
            opened.append($0.absoluteString); return true
        }
        panes.openPane(for: .location)
        panes.openPane(for: .bluetooth)
        #expect(panes.openFocus())
        #expect(
            opened == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices",
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth",
                "x-apple.systempreferences:com.apple.Focus-Settings.extension",
            ])
    }

    @Test("Automation opens at its own anchor, or at Privacy & Security (R4.b of SPEC-FURL-2026-11-10-006)")
    func automationAnchor() {
        var opened: [String] = []
        let panes = SystemSettingsPanes {
            opened.append($0.absoluteString); return opened.count > 1
        }
        panes.openAutomationPane()
        #expect(
            opened == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
                "x-apple.systempreferences:com.apple.preference.security",
            ])
    }

    @Test("Focus that does not open says so (R10.d)", .tags(.negative))
    func focusFails() {
        let panes = SystemSettingsPanes { _ in false }
        #expect(!panes.openFocus())
    }

    @Test("when the pane's link does not open, Privacy & Security opens", .tags(.negative))
    func fallsBack() {
        var opened: [String] = []
        let panes = SystemSettingsPanes { url in
            opened.append(url.absoluteString)
            return !url.absoluteString.contains("Privacy_")
        }
        panes.openPane(for: .screenRecording)
        #expect(
            opened == [
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                "x-apple.systempreferences:com.apple.preference.security",
            ])
    }
}

@Suite("Main app login item")
struct MainAppLoginItemTests {
    @Test("each SMAppService status reads as its own login item status")
    func statuses() {
        #expect(MainAppLoginItem.status(of: .enabled) == .enabled)
        #expect(MainAppLoginItem.status(of: .notRegistered) == .notRegistered)
        #expect(MainAppLoginItem.status(of: .requiresApproval) == .requiresApproval)
        #expect(MainAppLoginItem.status(of: .notFound) == .notFound)
    }
}
