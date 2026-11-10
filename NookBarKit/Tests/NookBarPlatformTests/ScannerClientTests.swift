import Foundation
import NookBarCore
import NookBarPlatform
import NookBarScannerInterface
import Synchronization
import Testing

/// A scanner that answers with a fixed version and a fixed scan reply, or never answers; it keeps the process IDs it
/// was asked to read.
private final class FakeScanner: NSObject, NookBarScannerProtocol, Sendable {
    let answer: String?
    let scanReply: ScanReply?
    /// The menus read's reply: whether trusted and the edge, or no reply at all.
    let menusReply: (trusted: Bool, end: Double)?
    /// The press's wire code (BAR-15).
    let pressReply: Int32?
    let requested = Mutex<[Int32]>([])
    let pressed = Mutex<[String?]>([])

    init(
        answer: String?, scanReply: ScanReply? = nil, menusReply: (trusted: Bool, end: Double)? = nil,
        pressReply: Int32? = nil
    ) {
        self.answer = answer
        self.scanReply = scanReply
        self.menusReply = menusReply
        self.pressReply = pressReply
    }

    func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?,
        withReply reply: @escaping @Sendable (Int32) -> Void
    ) {
        requested.withLock { $0 = [processIdentifier] }
        pressed.withLock { $0 = [identifier, title, description] }
        if let pressReply {
            reply(pressReply)
        }
    }

    func version(withReply reply: @escaping @Sendable (String) -> Void) {
        if let answer {
            reply(answer)
        }
    }

    func scan(_ request: ScanRequest, withReply reply: @escaping @Sendable (ScanReply) -> Void) {
        requested.withLock { $0 = request.processIdentifiers }
        if let scanReply {
            reply(scanReply)
        }
    }

    func menusEnd(ofProcess processIdentifier: Int32, withReply reply: @escaping @Sendable (Bool, Double) -> Void) {
        requested.withLock { $0 = [processIdentifier] }
        if let menusReply {
            reply(menusReply.trusted, menusReply.end)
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

    func client(timeout: Duration, requirement: String? = nil) -> ScannerClient {
        let endpoint = Endpoint(value: listener.endpoint)
        return ScannerClient(timeout: timeout) {
            let connection = NSXPCConnection(listenerEndpoint: endpoint.value)
            if let requirement {
                connection.setCodeSigningRequirement(requirement)
            }
            return connection
        }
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

    private static let targets = [
        ScanTarget(processIdentifier: 501, bundleIdentifier: "com.lucasvu-labs.nookbar", name: "NookBar"),
        ScanTarget(processIdentifier: 77, bundleIdentifier: "com.example.notes", name: "Notes"),
        ScanTarget(processIdentifier: 78, bundleIdentifier: "com.example.idle", name: "Idle"),
    ]

    @Test("a scan sends the targets' process IDs and reads the reply with their bundles and names")
    func scanMapsTheReply() async throws {
        let reply = ScanReply(
            trusted: true,
            apps: [
                ScannedApp(
                    processIdentifier: 501, outcome: .read,
                    elements: [
                        ScannedElement(
                            identifier: "com.lucasvu-labs.nookbar.icon", title: nil, itemDescription: "NookBar",
                            frame: ElementFrame(x: 2006, y: 3.5, width: 24, height: 24))
                    ]),
                ScannedApp(
                    processIdentifier: 77, outcome: .read,
                    elements: [
                        ScannedElement(
                            identifier: nil, title: "Notes", itemDescription: nil,
                            frame: ElementFrame(x: 1900, y: 3.5, width: 30, height: 24)),
                        ScannedElement(identifier: nil, title: "no frame", itemDescription: nil, frame: nil),
                    ]),
                ScannedApp(processIdentifier: 999, outcome: .read, elements: []),
            ],
            droppedElements: 2)
        let scanner = FakeScanner(answer: nil, scanReply: reply)
        let service = FakeService(exporting: scanner)
        let scan = try await service.client(timeout: .seconds(2)).scan(Self.targets)
        withExtendedLifetime(service) {}
        #expect(scanner.requested.withLock { $0 } == [501, 77, 78])
        #expect(scan.trusted)
        #expect(scan.apps.map(\.target.processIdentifier) == [501, 77, 78])
        #expect(scan.apps.map(\.outcome) == [.read, .read, .notReached])
        #expect(scan.items.map(\.reading.bundleIdentifier) == ["com.lucasvu-labs.nookbar", "com.example.notes"])
        #expect(scan.items.map(\.appName) == ["NookBar", "Notes"])
        #expect(scan.items.first?.reading.identifier == "com.lucasvu-labs.nookbar.icon")
        #expect(scan.items.first?.reading.description == "NookBar")
        #expect(scan.items.first?.reading.frame == ScreenRect(x: 2006, y: 3.5, width: 24, height: 24))
        #expect(scan.droppedElements == 3)
    }

    @Test("every outcome of the reply reads as NookBarCore's")
    func outcomes() async throws {
        let apps = ScannerOutcome.allCases.enumerated().map { index, outcome in
            ScannedApp(processIdentifier: Int32(index + 1), outcome: outcome)
        }
        let targets = apps.map { ScanTarget(processIdentifier: $0.processIdentifier, bundleIdentifier: nil, name: "") }
        let scanner = FakeScanner(answer: nil, scanReply: ScanReply(trusted: false, apps: apps))
        let service = FakeService(exporting: scanner)
        let scan = try await service.client(timeout: .seconds(2)).scan(targets)
        withExtendedLifetime(service) {}
        #expect(!scan.trusted)
        #expect(
            scan.apps.map(\.outcome) == [.read, .noExtrasBar, .timedOut, .notTrusted, .refused, .notReached, .failed])
    }

    @Test("a scan that gets no reply fails at 1 s with timedOut, and does not crash", .tags(.negative))
    func scanTimesOut() async {
        let service = FakeService(exporting: FakeScanner(answer: nil, scanReply: nil))
        let start = ContinuousClock.now
        await #expect(throws: ScannerError.timedOut) {
            try await service.client(timeout: .seconds(2)).scan(Self.targets)
        }
        withExtendedLifetime(service) {}
        let waited = start.duration(to: .now)
        #expect(waited >= .seconds(1))
        #expect(waited < .milliseconds(1900))
    }

    @Test("a peer whose signature does not meet the requirement leaves the scan unavailable", .tags(.negative))
    func requirement() async throws {
        let scanner = FakeScanner(answer: "1.0 (1)", scanReply: ScanReply(trusted: true, apps: []))
        let service = FakeService(exporting: scanner)
        // The same service answers a connection that sets no requirement.
        _ = try await service.client(timeout: .seconds(2)).scan(Self.targets)
        #expect(scanner.requested.withLock { $0 } == [501, 77, 78])
        scanner.requested.withLock { $0 = [] }
        let client = service.client(timeout: .seconds(2), requirement: NookBarScannerService.codeSigningRequirement)
        let start = ContinuousClock.now
        await #expect {
            try await client.scan(Self.targets)
        } throws: { error in
            guard case ScannerError.unavailable = error else { return false }
            return true
        }
        withExtendedLifetime(service) {}
        // The request, which holds only process IDs, may reach the peer; its reply never reaches NookBar.
        #expect(start.duration(to: .now) < .seconds(1))
    }

    @Test("a scan waits one second by default")
    func defaultScanTimeout() {
        #expect(ScannerClient.defaultScanTimeout == .seconds(1))
    }

    @Test("connects to the service that NookBarScanner's bundle identifier names")
    func serviceName() {
        #expect(NookBarScannerService.name == "com.lucasvu-labs.nookbar.NookBarScanner")
    }

    @Test("the app menus' end comes from the service for the app NookBar names (R8)")
    func menusEnd() async throws {
        let scanner = FakeScanner(answer: "1.0 (1)", menusReply: (true, 700))
        let service = FakeService(exporting: scanner)
        #expect(try await service.client(timeout: .seconds(2)).menusEnd(of: 314) == 700)
        #expect(scanner.requested.withLock { $0 } == [314])
    }

    @Test("R1 of slice 14: a press goes to the service for the process and item NookBar names, and its code comes back")
    func press() async throws {
        let scanner = FakeScanner(answer: "1.0 (1)", pressReply: PressCode.pressed.wire)
        let service = FakeService(exporting: scanner)
        let client = service.client(timeout: .seconds(2))
        #expect(
            try await client.press(processIdentifier: 314, identifier: nil, title: "Wi-Fi", description: "Wi-Fi")
                == .pressed)
        #expect(scanner.requested.withLock { $0 } == [314])
        #expect(scanner.pressed.withLock { $0 } == [nil, "Wi-Fi", "Wi-Fi"])
        let failing = FakeService(exporting: FakeScanner(answer: "1.0 (1)", pressReply: PressCode.failed(-25204).wire))
        #expect(
            try await failing.client(timeout: .seconds(2)).press(
                processIdentifier: 314, identifier: "a", title: nil, description: nil) == .failed(-25204))
        #expect(ScannerClient.defaultPressTimeout == .milliseconds(2500))
    }

    @Test("an untrusted service, or an app with no menus, gives no menus' end", .tags(.negative))
    func noMenusEnd() async throws {
        let untrusted = FakeService(exporting: FakeScanner(answer: "1.0 (1)", menusReply: (false, 700)))
        #expect(try await untrusted.client(timeout: .seconds(2)).menusEnd(of: 314) == nil)
        let noMenus = FakeService(exporting: FakeScanner(answer: "1.0 (1)", menusReply: (true, .nan)))
        #expect(try await noMenus.client(timeout: .seconds(2)).menusEnd(of: 314) == nil)
    }

    @Test("a service that does not answer the menus read fails within 300 ms", .tags(.negative))
    func menusEndTimesOut() async {
        let service = FakeService(exporting: FakeScanner(answer: "1.0 (1)"))
        let client = service.client(timeout: .seconds(2))
        let start = ContinuousClock.now
        await #expect(throws: ScannerError.timedOut) {
            _ = try await client.menusEnd(of: 314)
        }
        #expect(start.duration(to: .now) < .milliseconds(900))
        #expect(ScannerClient.defaultMenusTimeout == .milliseconds(300))
    }
}
