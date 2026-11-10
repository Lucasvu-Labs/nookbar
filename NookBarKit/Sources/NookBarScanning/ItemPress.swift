import ApplicationServices
import Foundation
import NookBarScannerInterface

/// The one Accessibility action NookBar sends another app (BAR-15; R1 of slice 14; ADR-FURL-2026-11-10-003): AXPress
/// on one item of an app's extras menu bar, when the app asks for a click that found no room on the bar.
public protocol AccessibilityPressing: AccessibilityReading {
    /// Presses `element` once with a messaging timeout of `seconds`, and gives the error macOS returned.
    func press(_ element: Element, seconds: Float) -> AXError
}

extension SystemAccessibility: AccessibilityPressing {
    public func press(_ element: AXUIElement, seconds: Float) -> AXError {
        AXUIElementSetMessagingTimeout(element, seconds)
        return AXUIElementPerformAction(element, kAXPressAction as CFString)
    }
}

/// Finds the item the app named in the extras menu bar of its process and presses it once (R1): by identifier, or by
/// title and description when it has none; the service's own trust is read first, and nothing is pressed while it is
/// not trusted, nor when no element or several match.
public struct ItemPress<Reader: AccessibilityPressing> {
    /// How long the app's answer to AXPress may take.
    public static var timeout: Float { 2 }
    /// How long after the app asked the press may still start: the app waits 2.5 s, and AXPress may take 2 s, so a
    /// press that starts later could open a menu after the app showed "no room" and ended its lease.
    public static var latestStart: Duration { .milliseconds(400) }

    private let reader: Reader

    public init(reader: Reader) {
        self.reader = reader
    }

    public func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?,
        requestedAt: ContinuousClock.Instant = .now
    ) -> PressCode {
        guard reader.isTrusted() else { return .notTrusted }
        guard case .value(let bar) = reader.extrasBar(of: processIdentifier),
            case .value(let children) = reader.children(of: bar)
        else { return .notFound }
        let matches = children.filter { child in
            guard case .value(let attributes) = reader.attributes(of: child) else { return false }
            if let identifier, !identifier.isEmpty {
                return attributes.identifier == identifier
            }
            return (attributes.identifier ?? "").isEmpty && attributes.title == title
                && attributes.description == description && (title != nil || description != nil)
        }
        guard matches.count == 1, let element = matches.first else { return .notFound }
        guard requestedAt.duration(to: .now) <= Self.latestStart else { return .timedOut }
        switch reader.press(element, seconds: Self.timeout) {
        case .success: return .pressed
        case .cannotComplete: return .timedOut
        case let error: return .failed(error.rawValue)
        }
    }
}
