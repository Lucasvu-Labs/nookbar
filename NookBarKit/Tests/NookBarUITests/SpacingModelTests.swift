import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// A spacing store in memory: what Apply and Restore did, and a failure to give.
nonisolated final class MemorySpacingStore: SystemSpacingStoring, @unchecked Sendable {
    var reading: SpacingReading
    var failure: SystemSpacingError?
    private(set) var applied: [SystemSpacing] = []
    private(set) var restores = 0

    init(_ reading: SpacingReading = SpacingReading()) {
        self.reading = reading
    }

    func current() -> SpacingReading {
        reading
    }

    func apply(_ spacing: SystemSpacing) throws {
        if let failure { throw failure }
        applied.append(spacing)
        reading = SpacingReading(spacing: spacing.spacing, padding: spacing.padding)
    }

    func restore() throws {
        if let failure { throw failure }
        restores += 1
        reading = SpacingReading()
    }
}

@MainActor
@Suite("Spacing model")
struct SpacingModelTests {
    @Test("R4.a: with no key set the steppers start at 8 and 6, and nothing is written by showing the pane")
    func startsAtSuggestion() {
        let store = MemorySpacingStore()
        let model = SpacingModel(store: store)
        model.reload()
        #expect(model.spacing == 8)
        #expect(model.padding == 6)
        #expect(store.applied.isEmpty)
        #expect(store.restores == 0)
        #expect(AdvancedPane.uses(model.current).contains("macOS default"))
    }

    @Test("R4.c: a stored 30 starts the spacing stepper at 16")
    func startsClamped() {
        let model = SpacingModel(store: MemorySpacingStore(SpacingReading(spacing: 30, padding: 4)))
        #expect(model.spacing == 16)
        #expect(model.padding == 4)
    }

    @Test("R1.a, R1.b: Apply writes the clamped values once and says how other apps take them")
    func apply() {
        let store = MemorySpacingStore()
        let model = SpacingModel(store: store)
        var events: [SpacingEvent] = []
        model.onEvent = { events.append($0) }
        model.spacing = 40
        model.padding = 1
        model.apply()
        #expect(store.applied == [SystemSpacing(spacing: 16, padding: 2)])
        #expect(model.message == .applied)
        #expect(events.map(\.logLine) == ["System spacing applied: 16 and 2"])
        #expect(model.current == SpacingReading(spacing: 16, padding: 2))
    }

    @Test("R1.c: a failed Apply shows its domain and code and logs it", .tags(.negative))
    func applyFails() {
        let store = MemorySpacingStore(SpacingReading(spacing: 10, padding: 4))
        store.failure = .readBackDiffers
        let model = SpacingModel(store: store)
        var events: [SpacingEvent] = []
        model.onEvent = { events.append($0) }
        model.apply()
        #expect(model.message == .failed(.readBackDiffers))
        #expect(model.message?.text.contains("NookBar.SystemSpacing 2") == true)
        #expect(events.map(\.logLine) == ["System spacing not applied: NookBar.SystemSpacing 2"])
        #expect(model.current == SpacingReading(spacing: 10, padding: 4))
    }

    @Test("R2.c, U2: Reset All Settings leaves the spacing keys alone", .tags(.negative))
    func resetLeavesSpacing() {
        let settings = FakeSettingsStore()
        let store = MemorySpacingStore(SpacingReading(spacing: 12, padding: 5))
        let model = SettingsModel(
            store: settings,
            language: LanguageModel(store: FakeLanguageStore(), restarter: FakeRestarter(), shipped: ["en", "vi"]),
            about: .fake(), permissions: .fake(store: settings), loginItem: .fake(), menuBar: .fake(),
            spacing: SpacingModel(store: store))
        model.askToReset()
        model.confirmReset()
        #expect(store.restores == 0)
        #expect(store.applied.isEmpty)
        #expect(store.reading == SpacingReading(spacing: 12, padding: 5))
    }

    @Test("R2.a: Restore asks the store once and the steppers go back to the suggestion")
    func restore() {
        let store = MemorySpacingStore(SpacingReading(spacing: 12, padding: 5))
        let model = SpacingModel(store: store)
        model.restore()
        #expect(store.restores == 1)
        #expect(model.message == .restored)
        #expect(model.spacing == 8)
        #expect(model.padding == 6)
    }
}
