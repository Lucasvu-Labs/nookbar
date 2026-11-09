import AppKit
import NookBarCore

/// The changes after which the rules read their time windows again (RULE-06, R9 of slice 9): the Mac woke, the clock
/// was set, the time zone or the day changed. Notifications only, observed between `start` and `stop`.
@MainActor
public final class ClockChanges: ClockChangeWatching {
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    public init() {}

    public func start(_ handler: @escaping @MainActor () -> Void) {
        stop()
        let workspace = NSWorkspace.shared.notificationCenter
        let names: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.didWakeNotification), (.default, .NSSystemClockDidChange),
            (.default, .NSSystemTimeZoneDidChange), (.default, .NSCalendarDayChanged),
        ]
        for (center, name) in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            }
            observers.append((center, token))
        }
    }

    public func stop() {
        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
        observers = []
    }
}
