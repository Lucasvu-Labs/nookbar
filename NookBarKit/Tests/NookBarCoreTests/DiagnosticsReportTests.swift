import Foundation
import NookBarCore
import Testing

@Suite("Diagnostics")
struct DiagnosticsReportTests {
    private let facts = DiagnosticsFacts(
        appVersion: "0.1", appBuild: "7", macOSVersion: "27.2 (26B123)", architecture: "arm64",
        interfaceLanguage: "vi", languageChoice: "system", scanner: .answered(milliseconds: 42), displays: 2,
        notch: true, settings: NookBarSettings(settingsWindow: SettingsWindowState(section: .about)),
        previousSession: .endedAbnormally, setAsideFiles: 1
    )

    @Test("the summary gives versions, the scanner, displays, the last start, set-aside files and settings")
    func content() {
        let lines = DiagnosticsReport.text(facts).split(separator: "\n").map(String.init)
        #expect(
            lines == [
                "NookBar 0.1 (7)",
                "macOS 27.2 (26B123), arm64",
                "Interface language: vi (choice: system)",
                "NookBarScanner: answered in 42 ms",
                "Displays: 2, notch: yes",
                "Last start: after an abnormal end",
                "Data files set aside: 1",
                "Settings window section: about",
            ])
    }

    @Test("the scanner and the last start read the same way in every state")
    func states() {
        var other = facts
        other.scanner = .notAnswering
        other.previousSession = .clean
        other.notch = false
        let text = DiagnosticsReport.text(other)
        #expect(text.contains("NookBarScanner: not answering"))
        #expect(text.contains("Last start: clean"))
        #expect(text.contains("notch: no"))
    }

    @Test("the summary holds no account name, host name or other app's bundle ID", .tags(.negative))
    func noNames() {
        let text = DiagnosticsReport.text(facts)
        #expect(!text.isEmpty)
        #expect(!text.contains(NSUserName()))
        #expect(!text.contains(ProcessInfo.processInfo.hostName))
        #expect(!text.contains("com."))
        #expect(!text.contains("/"))
    }
}
