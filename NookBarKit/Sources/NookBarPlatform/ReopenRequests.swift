import Foundation

/// The `<bundle ID>.reopen` distributed notification that a later copy posts before it exits, with the earlier copy's
/// process ID as its object (ADR-WS-2026-10-23-001).
public final class ReopenRequests {
    public static func name(bundleIdentifier: String) -> Notification.Name {
        Notification.Name("\(bundleIdentifier).reopen")
    }

    /// Asks the copy with that process ID to open Settings.
    public static func post(bundleIdentifier: String, to processIdentifier: Int32) {
        DistributedNotificationCenter.default().postNotificationName(
            name(bundleIdentifier: bundleIdentifier),
            object: String(processIdentifier),
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private var observer: (any NSObjectProtocol)?

    /// Calls `handler` on the main actor whenever a request names this process.
    public init(
        bundleIdentifier: String,
        processIdentifier: Int32 = getpid(),
        handler: @escaping @MainActor @Sendable () -> Void
    ) {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.name(bundleIdentifier: bundleIdentifier),
            object: String(processIdentifier),
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }
}
