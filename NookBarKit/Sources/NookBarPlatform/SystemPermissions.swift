import ApplicationServices
import CoreGraphics
import NookBarCore
import os

/// Accessibility and Screen Recording as macOS reports them (PERM-01, PERM-02, ADR-FURL-2026-11-07-001). `isGranted`
/// uses only checks that never show a prompt. `request` holds the only calls in NookBar's shipped code that ask macOS
/// for a permission, and NookBar calls it only when the user presses Allow…; `PermissionBoundaryTests` keeps it so.
@MainActor
public final class SystemPermissions: PermissionChecking, PermissionRequesting {
    /// The four macOS calls, which tests replace to count them.
    public struct Calls {
        public var isTrusted: () -> Bool
        public var askForTrust: () -> Bool
        public var mayRecordScreen: () -> Bool
        public var askToRecordScreen: () -> Bool

        public init(
            isTrusted: @escaping () -> Bool,
            askForTrust: @escaping () -> Bool,
            mayRecordScreen: @escaping () -> Bool,
            askToRecordScreen: @escaping () -> Bool
        ) {
            self.isTrusted = isTrusted
            self.askForTrust = askForTrust
            self.mayRecordScreen = mayRecordScreen
            self.askToRecordScreen = askToRecordScreen
        }

        /// macOS itself. The prompt option's key is the value of `kAXTrustedCheckOptionPrompt`, a global that Swift 6
        /// does not let concurrent code read.
        public static var macOS: Calls {
            Calls(
                isTrusted: { AXIsProcessTrusted() },
                askForTrust: { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) },
                mayRecordScreen: { CGPreflightScreenCaptureAccess() },
                askToRecordScreen: { CGRequestScreenCaptureAccess() }
            )
        }
    }

    private let calls: Calls

    public init(calls: Calls = .macOS) {
        self.calls = calls
    }

    public func isGranted(_ permission: Permission) -> Bool {
        switch permission {
        case .accessibility: calls.isTrusted()
        case .screenRecording: calls.mayRecordScreen()
        }
    }

    /// macOS shows its prompt for Accessibility whenever NookBar is not trusted, and for Screen Recording only the
    /// first time; either way the answer comes later, so this returns the state as it is now.
    @discardableResult
    public func request(_ permission: Permission) -> Bool {
        NookBarLog.app.notice("Asked macOS for \(permission.rawValue, privacy: .public)")
        switch permission {
        case .accessibility: return calls.askForTrust()
        case .screenRecording: return calls.askToRecordScreen()
        }
    }
}
