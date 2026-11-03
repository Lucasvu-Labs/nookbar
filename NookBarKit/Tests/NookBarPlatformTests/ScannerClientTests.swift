import Foundation
import NookBarPlatform
import NookBarScannerInterface
import Testing

/// A scanner that answers with a fixed version, or never answers.
private final class FakeScanner: NSObject, NookBarScannerProtocol {
    let answer: String?

    init(answer: String?) {
        self.answer = answer
    }

    func version(withReply reply: @escaping @Sendable (String) -> Void) {
        if let answer {
            reply(answer)
        }
    }
}

private struct Endpoint: @unchecked Sendable {
    let value: NSXPCListenerEndpoint
}

/// An anonymous listener in the test process: it exports a fake scanner, or refuses every connection.
private final class FakeService: NSObject, NSXPCListenerDelegate {
    private let exported: FakeScanner?
    private let listener = NSXPCListener.anonymous()

    init(exporting exported: FakeScanner?) {
        self.exported = exported
        super.init()
        listener.delegate = self
        listener.resume()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let exported else { return false }
        connection.exportedInterface = NookBarScannerService.makeInterface()
        connection.exportedObject = exported
        connection.resume()
        return true
    }

    func client(timeout: Duration) -> ScannerClient {
        let endpoint = Endpoint(value: listener.endpoint)
        return ScannerClient(timeout: timeout) { NSXPCConnection(listenerEndpoint: endpoint.value) }
    }
}

@Suite("Scanner client")
struct ScannerClientTests {
    @Test("returns the service's version")
    func version() async throws {
        let service = FakeService(exporting: FakeScanner(answer: "1.2 (3)"))
        let version = try await service.client(timeout: .seconds(2)).version()
        #expect(version == "1.2 (3)")
    }

    @Test("fails with timedOut when the service does not answer in time")
    func timesOut() async {
        let service = FakeService(exporting: FakeScanner(answer: nil))
        let start = ContinuousClock.now
        await #expect(throws: ScannerError.timedOut) {
            try await service.client(timeout: .milliseconds(300)).version()
        }
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test("fails within two seconds when the connection breaks, and does not crash")
    func brokenConnection() async {
        let service = FakeService(exporting: nil)
        let start = ContinuousClock.now
        await #expect {
            try await service.client(timeout: ScannerClient.defaultTimeout).version()
        } throws: { error in
            guard case ScannerError.unavailable = error else { return false }
            return true
        }
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test("waits two seconds by default")
    func defaultTimeout() {
        #expect(ScannerClient.defaultTimeout == .seconds(2))
    }

    @Test("connects to the service that NookBarScanner's bundle identifier names")
    func serviceName() {
        #expect(NookBarScannerService.name == "com.lucasvu-labs.nookbar.NookBarScanner")
    }
}
