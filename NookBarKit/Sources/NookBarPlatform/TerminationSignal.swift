import Foundation

/// Turns SIGTERM, which `make kill` sends, into a normal quit, so that NookBar removes its status item and logs why
/// it quit.
public final class TerminationSignal {
    private let source: any DispatchSourceSignal

    public init(handler: @escaping @MainActor @Sendable () -> Void) {
        signal(SIGTERM, SIG_IGN)
        source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { handler() }
        }
        source.resume()
    }

    deinit {
        source.cancel()
    }
}
