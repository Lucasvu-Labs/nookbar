import Foundation
import NookBarPlatform
import Testing

@MainActor
private final class Counter {
    var value = 0
}

@Suite("Reopen requests")
struct ReopenRequestsTests {
    @Test("a request for this process calls the handler; one for another process does not")
    @MainActor
    func onlyRequestsForThisProcess() async throws {
        let bundle = "nookbar-tests-\(UUID().uuidString)"
        let counter = Counter()
        let requests = ReopenRequests(bundleIdentifier: bundle) { counter.value += 1 }
        ReopenRequests.post(bundleIdentifier: bundle, to: getpid() + 100_000)
        ReopenRequests.post(bundleIdentifier: bundle, to: getpid())

        let deadline = ContinuousClock.now + .seconds(2)
        while counter.value == 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(counter.value == 1)
        withExtendedLifetime(requests) {}
    }
}
