import Foundation
import NookBarCore
import NookBarScannerInterface
import Synchronization

public enum ScannerError: Error, Equatable, Sendable {
    /// The service did not answer in time.
    case timedOut
    /// The connection failed or was invalidated.
    case unavailable(String)
}

/// Asks NookBarScanner for its version over XPC. Each call opens a connection and closes it again; a call that gets
/// no answer in `timeout` fails with `ScannerError.timedOut` instead of waiting.
public struct ScannerClient: ScannerConnecting {
    public static let defaultTimeout: Duration = .seconds(2)

    private let timeout: Duration
    private let makeConnection: @Sendable () -> NSXPCConnection

    public init(serviceName: String = NookBarScannerService.name, timeout: Duration = defaultTimeout) {
        self.init(timeout: timeout) { NSXPCConnection(serviceName: serviceName) }
    }

    /// For tests: connect through `makeConnection`, for example to an anonymous listener's endpoint.
    public init(timeout: Duration, makeConnection: @escaping @Sendable () -> NSXPCConnection) {
        self.timeout = timeout
        self.makeConnection = makeConnection
    }

    public func version() async throws -> String {
        let answer = OneAnswer()
        let connection = makeConnection()
        connection.remoteObjectInterface = NookBarScannerService.makeInterface()
        connection.interruptionHandler = { answer.finish(.failure(ScannerError.unavailable("interrupted"))) }
        connection.invalidationHandler = { answer.finish(.failure(ScannerError.unavailable("invalidated"))) }
        connection.resume()
        defer { connection.invalidate() }

        let timeout = timeout
        let timer = Task {
            try await Task.sleep(for: timeout)
            answer.finish(.failure(ScannerError.timedOut))
        }
        defer { timer.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            answer.wait(continuation)
            let proxy =
                connection.remoteObjectProxyWithErrorHandler { error in
                    answer.finish(.failure(ScannerError.unavailable(error.localizedDescription)))
                } as? any NookBarScannerProtocol
            guard let proxy else {
                answer.finish(.failure(ScannerError.unavailable("no scanner interface")))
                return
            }
            proxy.version { answer.finish(.success($0)) }
        }
    }
}

/// The first result of a call, whichever comes first (the reply, an error or the timeout), delivered exactly once,
/// also when it comes before anyone waits for it.
private final class OneAnswer: Sendable {
    private enum State {
        case empty
        case waiting(CheckedContinuation<String, any Error>)
        case finished(Result<String, any Error>)
        case delivered
    }

    private let state = Mutex(State.empty)

    func wait(_ continuation: CheckedContinuation<String, any Error>) {
        let result: Result<String, any Error>? = state.withLock { state in
            guard case .finished(let result) = state else {
                state = .waiting(continuation)
                return nil
            }
            state = .delivered
            return result
        }
        if let result {
            continuation.resume(with: result)
        }
    }

    func finish(_ result: Result<String, any Error>) {
        let continuation: CheckedContinuation<String, any Error>? = state.withLock { state in
            switch state {
            case .empty:
                state = .finished(result)
                return nil
            case .waiting(let continuation):
                state = .delivered
                return continuation
            case .finished, .delivered:
                return nil
            }
        }
        continuation?.resume(with: result)
    }
}
