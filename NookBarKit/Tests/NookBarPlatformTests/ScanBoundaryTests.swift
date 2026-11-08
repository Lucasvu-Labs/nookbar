import Foundation
import Testing

/// Where NookBar may read other apps through Accessibility, and that nothing acts on them (SCAN-01, INV1, INV2,
/// ADR-FURL-2026-11-08-001). S0's Debug-only probes in `NookBar/Probes/` stay apart.
@Suite("Scan boundaries")
struct ScanBoundaryTests {
    @Test("the scanner finds Accessibility reads, actions and event posts in planted lines", .tags(.negative))
    func scannerFindsThem() {
        #expect(
            SourceScan.accessibilityReads(
                in: "let app = AXUIElementCreateApplication(pid)\nAXUIElementCopyAttributeValue(app, name, &value)")
                == ["AXUIElementCreateApplication", "AXUIElementCopyAttributeValue"])
        #expect(
            SourceScan.actions(in: "AXUIElementPerformAction(item, kAXPressAction as CFString)") == [
                "AXUIElementPerformAction"
            ])
        #expect(
            SourceScan.actions(
                in: "let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,\ne.post(tap: .cghidEventTap)")
                == ["CGEvent(", ".post(tap:"])
        #expect(SourceScan.actions(in: "/// `kCGEventSourceUserData` on every event").isEmpty)
    }

    @Test("only NookBarScanning reads other apps through Accessibility")
    func onlyTheScannerModuleReads() throws {
        let readers = try SourceScan.shippedFiles().filter { !SourceScan.accessibilityReads(in: $0.text).isEmpty }
        #expect(!readers.isEmpty, "the scan found no Accessibility read, not even NookBarScanning's")
        let outside = readers.map(\.path).filter { !$0.hasPrefix(SourceScan.scannerModule) }
        #expect(outside.isEmpty, "Accessibility reads outside NookBarScanning:\n\(outside.joined(separator: "\n"))")
    }

    @Test("no shipped code presses, changes or posts events to another app's items")
    func nothingActs() throws {
        var problems: [String] = []
        for file in try SourceScan.shippedFiles() {
            problems += SourceScan.actions(in: file.text).map { "\(file.path): \($0)" }
        }
        #expect(problems.isEmpty, "Slice 3 only reads:\n\(problems.joined(separator: "\n"))")
    }
}
