import Foundation
import NookBarCore
import NookBarPlatform
import ServiceManagement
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
            }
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
        #expect(counted.trustChecks == 100)
        #expect(counted.screenChecks == 100)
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
