import Foundation
import Testing

@testable import NookBarPlatform

@Suite("ShellScriptRunner")
struct ShellScriptRunnerTests {
    @Test("commands run as zsh -f with a fixed environment, never Furl's own")
    func fixedEnvironment() {
        let process = ShellScriptRunner.makeProcess(command: "pgrep -x zoom.us")
        let environment = process.environment ?? [:]

        #expect(process.executableURL?.path == "/bin/zsh")
        #expect(process.arguments == ["-f", "-c", "pgrep -x zoom.us"])
        #expect(Set(environment.keys) == ["PATH", "HOME", "USER", "LOGNAME", "LANG"])
        #expect(environment["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
        #expect(environment["HOME"] == NSHomeDirectory())
    }

    @Test("a .zshenv another program planted does not run, though zsh runs it without -f")
    func startupFilesIgnored() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "furl-zshenv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let marker = folder.appending(path: "ran")
        try "touch '\(marker.path)'\n".write(to: folder.appending(path: ".zshenv"), atomically: true, encoding: .utf8)

        // As if ZDOTDIR had reached the command after all.
        let guarded = ShellScriptRunner.makeProcess(command: "true")
        guarded.environment?["ZDOTDIR"] = folder.path
        try guarded.run()
        guarded.waitUntilExit()
        #expect(!FileManager.default.fileExists(atPath: marker.path))

        let unguarded = Process()
        unguarded.executableURL = URL(filePath: "/bin/zsh")
        unguarded.arguments = ["-c", "true"]
        unguarded.environment = ["ZDOTDIR": folder.path, "PATH": ShellScriptRunner.searchPath]
        try unguarded.run()
        unguarded.waitUntilExit()
        #expect(FileManager.default.fileExists(atPath: marker.path))
    }

    @Test("a clean exit is true; a failure, an unknown tool or running out of time is false")
    func outcomes() async {
        let runner = ShellScriptRunner()
        let succeeded = await runner.run("test -d \"$HOME\"", timeout: .seconds(5))
        let failed = await runner.run("false", timeout: .seconds(5))
        let unknown = await runner.run("furl-no-such-tool", timeout: .seconds(5))
        let slow = await runner.run("sleep 5", timeout: .milliseconds(200))

        #expect(succeeded)
        #expect(!failed && !unknown && !slow)
    }
}
