import Darwin
import Foundation
import NookBarCore
import Testing

@testable import NookBarPlatform

@Suite("Single copy launch")
struct SingleCopyLaunchTests {
    @Test("a running process has a start time, later for a process started later")
    func startTimes() throws {
        let current = try #require(SingleCopyLaunch.runningCopy(processID: getpid()))
        let sleeper = Process()
        sleeper.executableURL = URL(filePath: "/bin/sleep")
        sleeper.arguments = ["5"]
        try sleeper.run()
        defer {
            sleeper.terminate()
            sleeper.waitUntilExit()
        }

        let later = try #require(SingleCopyLaunch.runningCopy(processID: sleeper.processIdentifier))
        #expect(current.processID == getpid())
        #expect(current.started < later.started)
        #expect(later.started <= Date())
        #expect(SingleCopy.decision(for: later, running: [current]) == .handOver(to: current.processID))
    }

    @Test("a process that has ended does not count, also while it is a zombie")
    func endedProcess() throws {
        var processID: pid_t = 0
        var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/usr/bin/true"), nil]
        defer { arguments.forEach { free($0) } }
        try #require(posix_spawn(&processID, "/usr/bin/true", nil, nil, &arguments, nil) == 0)

        // Waits for the exit but leaves the process unreaped, so the kernel still lists it, as a zombie.
        var exit = siginfo_t()
        try #require(waitid(P_PID, id_t(processID), &exit, WEXITED | WNOWAIT) == 0)
        #expect(kill(processID, 0) == 0)
        #expect(SingleCopyLaunch.runningCopy(processID: processID) == nil)

        var status: Int32 = 0
        try #require(waitpid(processID, &status, 0) == processID)
        #expect(SingleCopyLaunch.runningCopy(processID: processID) == nil)
    }

    @Test("hand-overs are announced under the bundle identifier")
    func notificationName() {
        #expect(SingleCopyLaunch.handOverName("com.lucasvu-labs.nookbar").rawValue == "com.lucasvu-labs.nookbar.reopen")
    }
}
