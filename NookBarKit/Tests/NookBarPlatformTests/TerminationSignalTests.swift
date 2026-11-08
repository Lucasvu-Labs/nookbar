import Foundation
import NookBarPlatform
import Testing

/// SIGHUP and SIGINT quit NookBar the normal way, as SIGTERM does (HIDE-16, R7). The test sends them to its own
/// process, which ignores them while the handler is installed; SIGTERM is left to `make smoke`.
@Suite("Termination signals", .serialized)
@MainActor
struct TerminationSignalTests {
    private func wait(seconds: Double = 2, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test("SIGHUP and SIGINT reach the handler, named for the log")
    func hangUpAndInterrupt() async {
        var received: [Int32] = []
        let signals = TerminationSignal { received.append($0) }
        kill(getpid(), SIGHUP)
        #expect(await wait { received == [SIGHUP] })
        kill(getpid(), SIGINT)
        #expect(await wait { received == [SIGHUP, SIGINT] })
        #expect(received.map(TerminationSignal.name(of:)) == ["SIGHUP", "SIGINT"])
        #expect(TerminationSignal.name(of: SIGTERM) == "SIGTERM")
        withExtendedLifetime(signals) {}
    }

    @Test("NookBar quits on SIGTERM, SIGHUP and SIGINT, and on no other signal", .tags(.negative))
    func quittingSignals() {
        #expect(TerminationSignal.quitting == [SIGTERM, SIGHUP, SIGINT])
        #expect(!TerminationSignal.quitting.contains(SIGUSR1))
    }
}
