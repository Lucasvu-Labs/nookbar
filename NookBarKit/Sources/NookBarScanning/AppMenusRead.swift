import Foundation
import NookBarScannerInterface

/// The read of the app menus' right edge NookBar asks for when a click on its icon would show a zone (HIDE-06, R8): the
/// service reads its own trust first and asks nothing while untrusted, then the app's menu bar and each menu's frame,
/// and starts no read once `deadline` has passed. Every call is a read; nothing here presses or changes an element.
public struct AppMenusRead<Reader: AccessibilityReading> {
    /// No read starts this long after the read began.
    public static var deadline: Duration { .milliseconds(200) }

    private let reader: Reader
    private let now: () -> ContinuousClock.Instant

    public init(reader: Reader, now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.reader = reader
        self.now = now
    }

    /// Whether the service was trusted, and the right edge of the app's menus, nil when it shows none or a read failed.
    public func read(_ processIdentifier: Int32) -> (trusted: Bool, menusEnd: Double?) {
        guard reader.isTrusted() else { return (false, nil) }
        let deadline = now().advanced(by: Self.deadline)
        guard case .value(let bar) = reader.menuBar(of: processIdentifier),
            case .value(let menus) = reader.children(of: bar)
        else { return (true, nil) }
        var end: Double?
        for menu in menus {
            guard now() < deadline else { break }
            guard case .value(let attributes) = reader.attributes(of: menu), let frame = attributes.frame,
                frame.width > 0, frame.x.isFinite, frame.width.isFinite
            else { continue }
            end = max(end ?? frame.x + frame.width, frame.x + frame.width)
        }
        return (true, end)
    }
}
