import Foundation
import NookBarCore
import NookBarScannerInterface
import os

/// Talks to the FurlScanner XPC service. Every call uses a short-lived connection and gives up after its
/// timeout (600 ms for scans, spec section 4.3), so a stuck service never stalls the app.
public struct ScannerServiceClient: ScannerHealthChecking {
    private let timeout: TimeInterval
    private let makeConnection: @Sendable () -> NSXPCConnection

    /// Connects to the service embedded in the app bundle.
    public init(timeout: TimeInterval = 0.6) {
        self.init(timeout: timeout) { NSXPCConnection(serviceName: FurlScannerService.name) }
    }

    /// Tests connect to an in-process anonymous listener instead.
    public init(timeout: TimeInterval, makeConnection: @escaping @Sendable () -> NSXPCConnection) {
        self.timeout = timeout
        self.makeConnection = makeConnection
    }

    public func health() async -> ScannerHealth {
        let version: String? = await call { scanner, reply in scanner.serviceVersion(withReply: reply) }
        return version.map(ScannerHealth.running(version:)) ?? .unreachable
    }

    /// The items these apps publish through Accessibility, or `nil` when the service did not answer in time.
    public func scan(processIDs: [Int32]) async -> [FurlScannedElement]? {
        let numbers = processIDs.map { NSNumber(value: $0) }
        return await call { scanner, reply in scanner.scanMenuBarItems(processIDs: numbers, withReply: reply) }
    }

    /// Sends one message; the reply, the connection error and the timer race, and the first one wins.
    private func call<Reply: Sendable>(
        _ invoke: @escaping @Sendable (FurlScannerProtocol, @escaping @Sendable (Reply) -> Void) -> Void
    ) async -> Reply? {
        let connection = XPCConnectionBox(makeConnection())
        connection.value.remoteObjectInterface = FurlScannerService.makeInterface()
        connection.value.resume()
        let answered = OSAllocatedUnfairLock(initialState: false)

        return await withCheckedContinuation { continuation in
            let finish: @Sendable (Reply?) -> Void = { result in
                let first = answered.withLock { done in
                    defer { done = true }
                    return !done
                }
                guard first else { return }
                continuation.resume(returning: result)
                connection.value.invalidate()
            }
            let proxy = connection.value.remoteObjectProxyWithErrorHandler { _ in finish(nil) }
            guard let scanner = proxy as? FurlScannerProtocol else {
                finish(nil)
                return
            }
            invoke(scanner) { reply in finish(reply) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }
}

/// NSXPCConnection is thread-safe but not marked Sendable; this box lets the reply, error and timeout paths share it.
private final class XPCConnectionBox: @unchecked Sendable {
    let value: NSXPCConnection

    init(_ value: NSXPCConnection) {
        self.value = value
    }
}
