import AppKit

/// Runs `refresh` each time NookBar becomes the active app, as when the user comes back from System Settings to a
/// NookBar window (PERM-03, PERM-08, LOGIN-01). No timer reads anything in between (PERF-02).
public final class AppActivation {
    private let center: NotificationCenter
    nonisolated(unsafe) private let observer: any NSObjectProtocol

    public init(center: NotificationCenter = .default, refresh: @escaping @MainActor () -> Void) {
        self.center = center
        observer = center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            _ in
            MainActor.assumeIsolated { refresh() }
        }
    }

    deinit {
        center.removeObserver(observer)
    }
}
