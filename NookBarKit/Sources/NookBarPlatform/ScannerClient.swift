import Foundation
import NookBarCore
import NookBarScannerInterface
import Synchronization

public enum ScannerError: Error, Equatable, Sendable {
    /// The service did not answer in time.
    case timedOut
    /// The connection failed or was invalidated, as when the service's signature does not meet the requirement.
    case unavailable(String)
}

/// Talks to NookBarScanner over XPC (SCAN-01, SCAN-02, SCAN-07). Each call opens a connection and closes it again, so
/// a service that crashed is started anew by launchd at the next call; a call that gets no answer in time fails with
/// `ScannerError.timedOut` instead of waiting.
public struct ScannerClient: ScannerConnecting {
    /// How long the version handshake waits.
    public static let defaultTimeout: Duration = .seconds(2)
    /// How long a scan waits: the service replies within about 600 ms, and launching it takes a few more.
    public static let defaultScanTimeout: Duration = .seconds(1)
    /// How long the read of the app menus' end waits, as a click on NookBar's icon waits for it (R8).
    public static let defaultMenusTimeout: Duration = .milliseconds(300)
    /// A press may wait 2 s for the app, and the reply a little more (BAR-15, ADR-FURL-2026-11-10-003).
    public static let defaultPressTimeout: Duration = .milliseconds(2500)

    private let timeout: Duration
    private let scanTimeout: Duration
    private let menusTimeout: Duration
    private let makeConnection: @Sendable () -> NSXPCConnection

    /// The real service, whose signature must meet `requirement` (SCAN-07) for both calls.
    public init(
        serviceName: String = NookBarScannerService.name, timeout: Duration = defaultTimeout,
        scanTimeout: Duration = defaultScanTimeout, menusTimeout: Duration = defaultMenusTimeout,
        requirement: String? = NookBarScannerService.codeSigningRequirement
    ) {
        self.init(timeout: timeout, scanTimeout: scanTimeout, menusTimeout: menusTimeout) {
            let connection = NSXPCConnection(serviceName: serviceName)
            if let requirement {
                connection.setCodeSigningRequirement(requirement)
            }
            return connection
        }
    }

    /// For tests: connect through `makeConnection`, for example to an anonymous listener's endpoint.
    public init(
        timeout: Duration, scanTimeout: Duration = defaultScanTimeout, menusTimeout: Duration = defaultMenusTimeout,
        makeConnection: @escaping @Sendable () -> NSXPCConnection
    ) {
        self.timeout = timeout
        self.scanTimeout = scanTimeout
        self.menusTimeout = menusTimeout
        self.makeConnection = makeConnection
    }

    public func version() async throws -> String {
        try await call(timeout: timeout) { proxy, answer in
            proxy.version { answer.finish(.success($0)) }
        }
    }

    public func scan(_ targets: [ScanTarget]) async throws -> MenuBarScan {
        let request = ScanRequest(processIdentifiers: targets.map(\.processIdentifier))
        let start = ContinuousClock.now
        let reply: ScanReply = try await call(timeout: scanTimeout) { proxy, answer in
            proxy.scan(request) { answer.finish(.success($0)) }
        }
        return Self.menuBarScan(reply, targets: targets, duration: start.duration(to: .now))
    }

    public func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?
    ) async throws -> PressOutcome {
        try await call(timeout: Self.defaultPressTimeout) { proxy, answer in
            proxy.press(
                processIdentifier: processIdentifier, identifier: identifier, title: title, description: description
            ) { code in
                answer.finish(.success(Self.outcome(PressCode(wire: code))))
            }
        }
    }

    /// The service's answer in NookBarCore's terms.
    static func outcome(_ code: PressCode) -> PressOutcome {
        switch code {
        case .pressed: .pressed
        case .notFound: .notFound
        case .notTrusted: .notTrusted
        case .timedOut: .timedOut
        case .failed(let error): .failed(error)
        }
    }

    public func menusEnd(of processIdentifier: Int32) async throws -> Double? {
        try await call(timeout: menusTimeout) { proxy, answer in
            proxy.menusEnd(ofProcess: processIdentifier) { trusted, end in
                answer.finish(.success(trusted && end.isFinite ? end : nil))
            }
        }
    }

    /// The reply in NookBarCore's terms: each app with the bundle and name NookBar asked with, the items of the apps
    /// it asked about, an element without a frame counted as dropped, and an app the reply left out as not reached.
    static func menuBarScan(_ reply: ScanReply, targets: [ScanTarget], duration: Duration) -> MenuBarScan {
        let asked = Dictionary(targets.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        var dropped = reply.droppedElements
        var answered: [Int32: ScanOutcome] = [:]
        var items: [ScannedItem] = []
        for app in reply.apps {
            guard let target = asked[app.processIdentifier], answered[app.processIdentifier] == nil else { continue }
            answered[app.processIdentifier] = ScanOutcome(app.outcome)
            for element in app.elements {
                guard let frame = element.frame else {
                    dropped += 1
                    continue
                }
                let reading = ItemReading(
                    bundleIdentifier: target.bundleIdentifier, identifier: element.identifier, title: element.title,
                    description: element.itemDescription,
                    frame: ScreenRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height))
                items.append(ScannedItem(reading: reading, appName: target.name))
            }
        }
        let apps = targets.map { target in
            AppScan(target: target, outcome: answered[target.processIdentifier] ?? .notReached)
        }
        return MenuBarScan(
            trusted: reply.trusted, apps: apps, items: items, droppedElements: dropped, duration: duration)
    }

    /// Opens a connection, sends one message through `send`, and waits up to `timeout` for its answer.
    private func call<Value: Sendable>(
        timeout: Duration,
        _ send: @escaping @Sendable (any NookBarScannerProtocol, OneAnswer<Value>) -> Void
    ) async throws -> Value {
        let answer = OneAnswer<Value>()
        let connection = makeConnection()
        connection.remoteObjectInterface = NookBarScannerService.makeInterface()
        connection.interruptionHandler = { answer.finish(.failure(ScannerError.unavailable("interrupted"))) }
        connection.invalidationHandler = { answer.finish(.failure(ScannerError.unavailable("invalidated"))) }
        connection.resume()
        defer { connection.invalidate() }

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
            send(proxy, answer)
        }
    }
}

extension ScanOutcome {
    /// NookBarScanner's outcome in NookBarCore's terms.
    init(_ outcome: ScannerOutcome) {
        self =
            switch outcome {
            case .read: .read
            case .noExtrasBar: .noExtrasBar
            case .timedOut: .timedOut
            case .notTrusted: .notTrusted
            case .refused: .refused
            case .notReached: .notReached
            case .failed: .failed
            }
    }
}

/// The first result of a call, whichever comes first (the reply, an error or the timeout), delivered exactly once,
/// also when it comes before anyone waits for it.
final class OneAnswer<Value: Sendable>: Sendable {
    private enum State {
        case empty
        case waiting(CheckedContinuation<Value, any Error>)
        case finished(Result<Value, any Error>)
        case delivered
    }

    private let state = Mutex(State.empty)

    func wait(_ continuation: CheckedContinuation<Value, any Error>) {
        let result: Result<Value, any Error>? = state.withLock { state in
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

    func finish(_ result: Result<Value, any Error>) {
        let continuation: CheckedContinuation<Value, any Error>? = state.withLock { state in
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
