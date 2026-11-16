import Foundation
import Testing

/// What the code that ships may not do with permissions (PERM-01, PERM-06, PERM-07, ADR-FURL-2026-11-16-001). S0's
/// probes in `NookBar/Probes/` are Debug only and stay apart: they ask for both permissions only through the owner's
/// `make probe-grants`, and G8 and G9 measured with an event tap.
@Suite("Permission boundaries")
struct PermissionBoundaryTests {
    /// The one file of the shipped code that may ask macOS for a permission.
    static let adapter = "NookBarKit/Sources/NookBarPlatform/SystemPermissions.swift"
    static let prompting = [
        "AXIsProcessTrustedWithOptions", "CGRequestScreenCaptureAccess",
        // Location and Bluetooth (slice 9, INV6): creating a central manager is what asks for Bluetooth.
        "requestWhenInUseAuthorization", "requestAlwaysAuthorization", "CBCentralManager(",
        // Automation of an AppleScript rule's app (INV2 of SPEC-FURL-2026-11-10-006): the read and the request are the
        // same call, so the adapter's tests count the flag it passes.
        "AEDeterminePermissionToAutomateTarget",
    ]

    @Test("only the permissions adapter asks macOS for a permission", .tags(.negative))
    func oneAdapterAsks() throws {
        let askers = try SourceScan.shippedFiles().filter { file in Self.prompting.contains(where: file.text.contains) }
        #expect(askers.map(\.path) == [Self.adapter])
    }

    @Test("no shipped code asks macOS for leave to post or listen to events (R7.c)", .tags(.negative))
    func noEventAccessRequests() throws {
        let askers = try SourceScan.shippedFiles().filter { file in
            SourceScan.eventAccessRequests.contains(where: file.text.contains)
        }
        #expect(askers.isEmpty, "\(askers.map(\.path))")
        #expect(SourceScan.eventAccessRequests.contains(where: "if !CGRequestPostEventAccess() {".contains))
    }

    @Test("the scanner finds event taps, HID managers and key monitors", .tags(.negative))
    func scannerFindsInputMonitoring() {
        #expect(
            SourceScan.inputMonitoring(in: "let m = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { _ in }")
                == ["a global monitor for key events"])
        #expect(
            SourceScan.inputMonitoring(in: "let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,") == [
                "CGEvent.tapCreate"
            ])
        #expect(
            SourceScan.inputMonitoring(in: "NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in }")
                .isEmpty)
    }

    @Test("no shipped code creates an event tap or a HID manager, or watches keys with a global monitor")
    func noInputMonitoring() throws {
        var problems: [String] = []
        for file in try SourceScan.shippedFiles() {
            problems += SourceScan.inputMonitoring(in: file.text).map { "\(file.path): \($0)" }
        }
        #expect(problems.isEmpty, "Input Monitoring would be needed:\n\(problems.joined(separator: "\n"))")
    }

    /// Each target's build settings in the project file: the blocks of `buildSettings = { … };`, by whether they sign
    /// with the app's entitlements or name NookBarScanner.
    static func buildSettings(signingWith marker: String) throws -> [String] {
        let project = try String(
            contentsOf: SourceScan.repository.appending(path: "NookBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        return project.components(separatedBy: "buildSettings = {").dropFirst()
            .map { $0.components(separatedBy: "};").first ?? "" }
            .filter { $0.contains(marker) }
    }

    /// The app's Info.plist merges the project's build settings with `NookBar/Info.plist` (slice 12); NookBarScanner has
    /// a file of its own (PERM-07, R5 of SPEC-FURL-2026-11-10-006).
    @Test("only the app carries the Apple Events entitlement and the Automation usage description (R5.b)")
    func appleEventsInTheAppOnly() throws {
        let entitlements = try String(
            contentsOf: SourceScan.repository.appending(path: "NookBar/NookBar.entitlements"), encoding: .utf8)
        #expect(entitlements.contains("<key>com.apple.security.automation.apple-events</key>\n\t<true/>"))
        let app = try Self.buildSettings(signingWith: "CODE_SIGN_ENTITLEMENTS = NookBar/NookBar.entitlements;")
        #expect(app.count == 2)
        for settings in app {
            #expect(settings.contains("INFOPLIST_KEY_NSAppleEventsUsageDescription = "))
        }
        let scanner = try Self.buildSettings(signingWith: "INFOPLIST_KEY_CFBundleDisplayName = NookBarScanner;")
        #expect(scanner.count == 2)
        for settings in scanner {
            #expect(!settings.contains("NSAppleEventsUsageDescription"))
            #expect(!settings.contains("CODE_SIGN_ENTITLEMENTS"))
        }
        let scannerPlist = try String(
            contentsOf: SourceScan.repository.appending(path: "NookBarScanner/Info.plist"), encoding: .utf8)
        #expect(!scannerPlist.contains("NSAppleEventsUsageDescription"))
        #expect(!scannerPlist.contains("com.apple.security.automation.apple-events"))
    }
}
