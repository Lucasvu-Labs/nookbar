import Foundation
import Testing

@testable import NookBarPlatform

@Suite("Interface language")
struct InterfaceLanguageTests {
    @Test("the choice is kept as AppleLanguages in the app's own domain, and following macOS removes it")
    func preference() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A suite named by an absolute path is a plist at that path, so the test writes nothing to ~/Library/Preferences.
        let suite = folder.appending(path: "language").path(percentEncoded: false)
        let defaults = try #require(UserDefaults(suiteName: suite))
        let preference = AppLanguagePreference(suite: suite, available: ["en", "vi"], systemLanguage: "vi")

        #expect(preference.systemLanguage == "vi")
        #expect(preference.chosen() == nil)
        preference.choose("vi")
        #expect(preference.chosen() == "vi")
        #expect(defaults.persistentDomain(forName: suite)?["AppleLanguages"] as? [String] == ["vi"])
        preference.choose(nil)
        #expect(preference.chosen() == nil)
        #expect(defaults.persistentDomain(forName: suite)?["AppleLanguages"] == nil)
    }

    @Test("the app opens again only after its process has ended")
    func waitsForExit() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let opened = folder.appending(path: "opened")
        let app = Process()
        app.executableURL = URL(filePath: "/bin/sleep")
        app.arguments = ["1"]
        try app.run()

        try AppRelauncher(
            command: ["/usr/bin/touch", opened.path(percentEncoded: false)], processID: app.processIdentifier
        )
        .openAfterExit()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!FileManager.default.fileExists(atPath: opened.path(percentEncoded: false)))

        app.waitUntilExit()
        #expect(try await appears(opened))
    }

    @Test("a path with spaces and quotes reaches the command whole")
    func pathIsOneArgument() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let opened = folder.appending(path: #"My "Furl"; touch x.app"#)
        let ended = Process()
        ended.executableURL = URL(filePath: "/usr/bin/true")
        try ended.run()
        ended.waitUntilExit()

        try AppRelauncher(
            command: ["/usr/bin/touch", opened.path(percentEncoded: false)], processID: ended.processIdentifier
        )
        .openAfterExit()

        #expect(try await appears(opened))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(names == [#"My "Furl"; touch x.app"#])
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "furl-relaunch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Waits up to three seconds for the shell to run its command.
    private func appears(_ file: URL) async throws -> Bool {
        for _ in 0..<30 {
            if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
