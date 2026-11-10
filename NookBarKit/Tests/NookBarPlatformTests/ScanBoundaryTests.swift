import Foundation
import Testing

/// Where NookBar may read other apps through Accessibility, that nothing presses or changes another app's element, and
/// that only EventDragger posts events (SCAN-01, HIDE-29, ADR-FURL-2026-11-10-003, ADR-FURL-2026-11-08-003). S0's
/// Debug-only probes in `NookBar/Probes/` stay apart.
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

    @Test(
        "an event posted outside EventDragger, or an Accessibility action anywhere, is found (R7.c)", .tags(.negative))
    func scannerFindsMisplacedActions() {
        let planted: [(path: String, text: String)] = [
            (
                "NookBarKit/Sources/NookBarUI/Elsewhere.swift",
                "let e = CGEvent(mouseEventSource: nil,\ne.post(tap: .cghidEventTap)"
            ),
            (SourceScan.eventAdapter, "let e = CGEvent(mouseEventSource: nil,\ne.post(tap: .cghidEventTap)"),
            (SourceScan.eventAdapter, "AXUIElementPerformAction(item, kAXPressAction as CFString)"),
        ]
        #expect(
            SourceScan.misplacedActions(in: planted) == [
                "NookBarKit/Sources/NookBarUI/Elsewhere.swift: CGEvent(",
                "NookBarKit/Sources/NookBarUI/Elsewhere.swift: .post(tap:",
                "\(SourceScan.eventAdapter): AXUIElementPerformAction",
            ])
    }

    @Test("only EventDragger creates or posts events, and no shipped code presses or changes another app's element")
    func onlyTheDraggerActs() throws {
        let files = try SourceScan.shippedFiles()
        let problems = SourceScan.misplacedActions(in: files)
        #expect(
            problems.isEmpty,
            "Only EventDragger posts, and nothing acts on another app:\n\(problems.joined(separator: "\n"))")
        let adapter = try #require(files.first { $0.path == SourceScan.eventAdapter })
        #expect(adapter.text.contains(".eventSourceUserData, value: SyntheticEvent.tag"))
        #expect(adapter.text.contains("CGPreflightPostEventAccess()"))
    }
}
