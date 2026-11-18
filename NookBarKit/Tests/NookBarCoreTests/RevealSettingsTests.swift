import Foundation
import NookBarCore
import Testing

@Suite("Slice 7 settings")
struct RevealSettingsTests {
    private func decode(_ json: String) throws -> NookBarSettings {
        try JSONDecoder().decode(NookBarSettings.self, from: Data(json.utf8))
    }

    @Test(
        "hover, click and scroll are on by default, the delay 300 ms, the icon shown, Quick Search ⌘⇧Space by default (SPEC-5 R2.a)"
    )
    func defaults() throws {
        let settings = try decode(#"{"menuBar": {}}"#)
        #expect(settings.menuBar.revealOnHover)
        #expect(settings.menuBar.revealOnClick)
        #expect(settings.menuBar.revealOnScroll)
        #expect(settings.menuBar.hoverDelay == 300)
        #expect(!settings.menuBar.iconHidden)
        #expect(settings.shortcuts.combo(for: .quickSearch) == .quickSearchDefault)
        let explicitOff = try decode(
            #"{"menuBar": {"revealOnHover": false, "revealOnClick": false, "revealOnScroll": false}}"#)
        #expect(!explicitOff.menuBar.revealOnHover)
        #expect(!explicitOff.menuBar.revealOnClick)
        #expect(!explicitOff.menuBar.revealOnScroll)
    }

    @Test("the new settings come back as written")
    func roundTrip() throws {
        var settings = NookBarSettings.defaults
        settings.menuBar.revealOnHover = true
        settings.menuBar.revealOnScroll = true
        settings.menuBar.hoverDelay = 500
        settings.menuBar.iconHidden = true
        settings.shortcuts.set(KeyCombo(keyCode: 4, modifiers: [.control, .option]), for: .toggleHidden)
        settings.shortcuts.set(nil, for: .quickSearch)
        let again = try JSONDecoder().decode(NookBarSettings.self, from: JSONEncoder().encode(settings))
        #expect(again == settings)
        #expect(again.shortcuts.combo(for: .quickSearch) == nil)
    }

    @Test("a hand-edited hover delay of 9 s reads as 2 s, and 10 ms as 100 ms", .tags(.negative))
    func clampedDelay() throws {
        #expect(try decode(#"{"menuBar": {"hoverDelay": 9000}}"#).menuBar.hoverDelay == 2000)
        #expect(try decode(#"{"menuBar": {"hoverDelay": 10}}"#).menuBar.hoverDelay == 100)
        #expect(try decode(#"{"menuBar": {"hoverDelay": "x"}}"#).menuBar.hoverDelay == 300)
    }

    @Test("Copy Diagnostics names the shortcuts line, and says when they are not set up")
    func diagnosticsLine() {
        let facts = DiagnosticsFacts(
            appVersion: "0.1", appBuild: "1", macOSVersion: "27.2", architecture: "arm64", interfaceLanguage: "en",
            languageChoice: "system", scanner: .notAsked, displays: 1, notch: false, settings: .defaults,
            previousSession: .clean, setAsideFiles: 0, permissions: [:], loginItem: .notRegistered,
            menuBar: MenuBarDiagnostics(reading: nil, decision: nil, scannerAnswering: true, scannerTrust: .noAnswerYet)
        )
        #expect(DiagnosticsReport.text(facts).contains("Shortcuts: not set up yet"))
        var withShortcuts = facts
        withShortcuts.shortcuts = ShortcutDiagnostics(
            actionsBound: 2, itemShortcuts: 1, notRegistered: 0, hover: false, click: false, scroll: false,
            iconHidden: false)
        #expect(
            DiagnosticsReport.text(withShortcuts).contains(
                "Shortcuts: 2 of 7 actions bound, 1 item shortcuts, 0 profile shortcuts, 0 not registered; reveal: hover off, click off, scroll off; icon shown"
            ))
    }
}
