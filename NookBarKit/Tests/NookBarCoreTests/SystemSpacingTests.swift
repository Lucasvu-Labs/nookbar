import Foundation
import NookBarCore
import Testing

@Suite("System spacing")
struct SystemSpacingTests {
    @Test("R1.b: values beyond the ranges are clamped, to 16 and 2", .tags(.negative))
    func clamps() {
        let spacing = SystemSpacing(spacing: 40, padding: 1)
        #expect(spacing.spacing == 16)
        #expect(spacing.padding == 2)
        #expect(SystemSpacing(spacing: 8, padding: 6) == SystemSpacing.suggested)
    }

    @Test("R4.a: with neither key set the steppers start at 8 and 6 and the line says macOS default")
    func unset() {
        let reading = SpacingReading()
        #expect(reading.startingValues == SystemSpacing(spacing: 8, padding: 6))
        #expect(reading.diagnosticsLine == "System spacing: macOS default and macOS default")
    }

    @Test("R4.c: a spacing of 30 starts the stepper at 16, an unset padding at 6")
    func outOfRange() {
        let reading = SpacingReading(spacing: 30, padding: nil)
        #expect(reading.startingValues == SystemSpacing(spacing: 16, padding: 6))
        #expect(reading.diagnosticsLine == "System spacing: 16 and macOS default")
        #expect(SpacingReading(spacing: 10, padding: 4).diagnosticsLine == "System spacing: 10 and 4")
    }

    @Test("R1.c: the errors keep their domain and codes, which the log and the pane name")
    func errors() {
        #expect(SystemSpacingError.errorDomain == "NookBar.SystemSpacing")
        #expect(SystemSpacingError.notSynchronized.errorCode == 1)
        #expect(SystemSpacingError.readBackDiffers.errorCode == 2)
        #expect((SystemSpacingError.readBackDiffers as NSError).domain == "NookBar.SystemSpacing")
        #expect(
            SpacingEvent.notApplied(.notSynchronized).logLine == "System spacing not applied: NookBar.SystemSpacing 1")
        #expect(
            SpacingEvent.notRestored(.readBackDiffers).logLine == "System spacing not restored: NookBar.SystemSpacing 2"
        )
        #expect(
            SpacingEvent.applied(SystemSpacing(spacing: 8, padding: 6)).logLine == "System spacing applied: 8 and 6")
        #expect(SpacingEvent.restored.logLine == "System spacing restored")
    }
}
