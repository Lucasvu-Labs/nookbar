import Foundation
import NookBarPlatform
import Testing

@Suite("Restart for a new language")
struct AppRestarterTests {
    @Test("a shell waits for this process for about 30 seconds at most, then opens a new copy of the bundle")
    func command() throws {
        // A bundle's URL is a directory's, as `Bundle.main.bundleURL` is, whether or not NookBar is installed there.
        let command = AppRestarter.command(
            waitingFor: 4321,
            thenOpen: URL(fileURLWithPath: "/Applications/NookBar.app", isDirectory: true)
        )
        #expect(command.executable.path == "/bin/sh")
        #expect(command.arguments.first == "-c")
        #expect(Array(command.arguments.suffix(2)) == ["4321", "/Applications/NookBar.app/"])
        let script = try #require(command.arguments.dropFirst().first)
        #expect(script.contains("kill -0"))
        #expect(script.contains("150"))
        #expect(script.contains("/usr/bin/open -n"))
    }

    @Test("the shell opens the bundle only after the process has ended")
    func waitsForTheProcess() throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["1"]
        try sleeper.run()
        let start = ContinuousClock.now

        // A bundle path that does not exist: `open` fails and starts nothing.
        let command = AppRestarter.command(
            waitingFor: sleeper.processIdentifier,
            thenOpen: URL(fileURLWithPath: "/nonexistent/NookBar-\(UUID().uuidString).app")
        )
        let shell = Process()
        shell.executableURL = command.executable
        shell.arguments = command.arguments
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        shell.waitUntilExit()

        #expect(ContinuousClock.now - start >= .milliseconds(800))
        #expect(shell.terminationStatus != 0)
        sleeper.waitUntilExit()
    }

    @Test("the arguments to pass reach the new copy after --args, as separate words")
    func passesArguments() throws {
        let command = AppRestarter.command(
            waitingFor: 4321,
            thenOpen: URL(fileURLWithPath: "/Applications/NookBar.app", isDirectory: true),
            passing: ["-NookBarDataFolder", "/tmp/a folder"]
        )
        #expect(
            Array(command.arguments.suffix(4)) == [
                "4321", "/Applications/NookBar.app/", "-NookBarDataFolder", "/tmp/a folder",
            ])
        let script = try #require(command.arguments.dropFirst().first)
        #expect(script.contains("--args"))
        #expect(!script.contains("NookBarDataFolder"))
    }

    @Test("an argument is never run as shell code", .tags(.negative))
    func argumentsAreNotInterpolated() throws {
        let canary = FileManager.default.temporaryDirectory.appending(path: "nookbar-restart-\(UUID().uuidString)")
        let command = AppRestarter.command(
            waitingFor: 999_999,
            thenOpen: URL(fileURLWithPath: "/nonexistent/NookBar-\(UUID().uuidString).app"),
            passing: ["$(touch \(canary.path))", "; touch \(canary.path)"]
        )
        let shell = Process()
        shell.executableURL = command.executable
        shell.arguments = command.arguments
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        shell.waitUntilExit()
        #expect(!FileManager.default.fileExists(atPath: canary.path))
    }
}

extension AppRestarterTests {
    @Test("a restart for Screen Recording says so after Restarting; one for a language keeps its line (R6.c, U4)")
    @MainActor
    func reasons() {
        #expect(AppRestarter().reason == .language)
        #expect(AppRestarter.Reason.language.rawValue == "for a new interface language")
        #expect(AppRestarter(reason: .screenRecording).reason.rawValue == "for screen-recording")
    }

    @Test(
        "a restart from the helper read as allowed for Accessibility says so after Restarting (R3.c of SPEC-FURL-2026-11-18-007)"
    )
    func accessibilityReason() {
        #expect(AppRestarter.Reason(rawValue: "for accessibility") != nil)
    }
}
