import Foundation
import NookBarCore
import NookBarPlatform
import Testing

@Suite("Single copy")
struct SingleCopyLaunchTests {
    @Test("this process is a live copy")
    func thisProcess() {
        #expect(SingleCopyLaunch.thisCopy()?.processIdentifier == getpid())
    }

    @Test("a process that has ended does not count as a copy")
    func endedProcess() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        #expect(SingleCopyLaunch.startTime(of: process.processIdentifier) == nil)
    }

    @Test("an app that does not run has no copies")
    func noCopies() {
        #expect(SingleCopyLaunch.otherCopies(bundleIdentifier: "nookbar-tests-\(UUID().uuidString)").isEmpty)
    }
}
