import Foundation

/// Turns SIGTERM, SIGHUP and SIGINT into a normal quit, so that NookBar removes its status items and `session.lock` and
/// logs why it quit (HIDE-16). `make kill` sends SIGTERM; a closed terminal sends SIGHUP; Control-C sends SIGINT.
public final class TerminationSignal {
    /// The signals that quit NookBar the normal way.
    public static let quitting: [Int32] = [SIGTERM, SIGHUP, SIGINT]

    private let signals: [Int32]
    private let sources: [any DispatchSourceSignal]

    public init(
        signals: [Int32] = TerminationSignal.quitting, handler: @escaping @MainActor @Sendable (Int32) -> Void
    ) {
        self.signals = signals
        for number in signals {
            signal(number, SIG_IGN)
        }
        sources = signals.map { number in
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { handler(number) }
            }
            source.resume()
            return source
        }
    }

    /// `SIGTERM`, `SIGHUP` or `SIGINT`, for the log.
    public static func name(of number: Int32) -> String {
        switch number {
        case SIGTERM: "SIGTERM"
        case SIGHUP: "SIGHUP"
        case SIGINT: "SIGINT"
        default: "signal \(number)"
        }
    }

    deinit {
        for source in sources {
            source.cancel()
        }
        for number in signals {
            signal(number, SIG_DFL)
        }
    }
}
