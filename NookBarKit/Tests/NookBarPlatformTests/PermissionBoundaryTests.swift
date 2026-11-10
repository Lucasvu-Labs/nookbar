import Foundation
import Testing

/// What the code that ships may not do with permissions (PERM-01, PERM-06, PERM-07, ADR-FURL-2026-11-07-001). S0's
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

    /// The app's Info.plist merges the project's build settings with `NookBar/Info.plist` (slice 12); NookBarScanner has
    /// a file of its own.
    @Test("the entitlements and Info.plist settings hold no Apple Events key")
    func noAppleEvents() throws {
        for path in [
            "NookBar/NookBar.entitlements", "NookBar.xcodeproj/project.pbxproj", "NookBarScanner/Info.plist",
            "NookBar/Info.plist",
        ] {
            let text = try String(contentsOf: SourceScan.repository.appending(path: path), encoding: .utf8)
            #expect(!text.contains("com.apple.security.automation.apple-events"), "\(path)")
            #expect(!text.contains("NSAppleEventsUsageDescription"), "\(path)")
        }
    }
}
