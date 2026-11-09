import Foundation
import Testing

/// Where global shortcuts are registered and where a Carbon event may be made (slice 7, R1.d, INV1, INV3): Carbon's
/// hotkeys only in NookBarPlatform's adapter, Carbon events only in the Debug bench, to NookBar's own event target.
@Suite("Hotkey boundaries")
struct HotkeyBoundaryTests {
    @Test("the scanner finds Carbon events outside the bench, outside DEBUG or to another target", .tags(.negative))
    func scannerFindsCarbonEvents() {
        let planted: [(path: String, text: String)] = [
            ("NookBarKit/Sources/NookBarUI/Elsewhere.swift", "CreateEvent(nil, 1, 2, 0, 0, &event)"),
            (SourceScan.hotkeyBench, "CreateEvent(nil, 1, 2, 0, 0, &event)\nSendEventToEventTarget(event, target)"),
            (
                SourceScan.hotkeyBench,
                "#if DEBUG\nCreateEvent(nil, 1, 2, 0, 0, &event)\nSendEventToEventTarget(event, GetApplicationEventTarget())\n#endif"
            ),
        ]
        #expect(
            SourceScan.misplacedCarbonEvents(in: planted) == [
                "NookBarKit/Sources/NookBarUI/Elsewhere.swift: CreateEvent(",
                "\(SourceScan.hotkeyBench): CreateEvent(",
                "\(SourceScan.hotkeyBench): SendEventToEventTarget",
            ])
        #expect(
            SourceScan.hotkeyRegistrations(in: [
                ("A.swift", "RegisterEventHotKey(code, flags, id, target, 0, &ref)"), ("B.swift", "let x = 1"),
            ]) == ["A.swift"])
    }

    @Test("no shipped code makes or sends a Carbon event but the Debug bench, to NookBar's own target (INV3)")
    func carbonEventsStayInTheBench() throws {
        let problems = SourceScan.misplacedCarbonEvents(in: try SourceScan.files())
        #expect(problems.isEmpty, "Carbon events outside the bench:\n\(problems.joined(separator: "\n"))")
    }

    @Test("only the Carbon adapter registers global shortcuts (R1.d)")
    func oneAdapterRegisters() throws {
        #expect(SourceScan.hotkeyRegistrations(in: try SourceScan.shippedFiles()) == [SourceScan.hotkeyAdapter])
    }
}
