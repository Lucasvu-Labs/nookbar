import ApplicationServices
import CoreBluetooth
import CoreGraphics
import CoreLocation
import CoreServices
import Foundation
import NookBarCore
import os

/// Accessibility, Screen Recording, Location and Bluetooth as macOS reports them (PERM-01, PERM-02,
/// ADR-FURL-2026-11-07-001, R7 of slice 9), and Automation of an AppleScript rule's app through `Automation` below
/// (PERM-07, ADR-FURL-2026-11-10-004). Every read uses a check that never shows a prompt. `request` holds the only
/// calls in NookBar's shipped code that ask macOS for a permission, and NookBar calls it only when the user presses
/// Allow… or Grant…; `PermissionBoundaryTests` keeps it so.
@MainActor
public final class SystemPermissions: PermissionChecking, PermissionRequesting {
    /// The macOS calls, which tests replace to count them. Location's and Bluetooth's default to answers that reach
    /// nothing, so a test that gives only the first four never touches CoreLocation or CoreBluetooth.
    public struct Calls {
        public var isTrusted: () -> Bool
        public var askForTrust: () -> Bool
        public var mayRecordScreen: () -> Bool
        public var askToRecordScreen: () -> Bool
        public var locationStatus: @MainActor () -> PermissionAuthorization
        public var askForLocation: @MainActor () -> Void
        public var bluetoothStatus: @MainActor () -> PermissionAuthorization
        public var askForBluetooth: @MainActor () -> Void
        /// Hands each change of Location's or Bluetooth's answer that macOS reports to the handler.
        public var watchChanges: @MainActor (@escaping @MainActor () -> Void) -> Void

        public init(
            isTrusted: @escaping () -> Bool,
            askForTrust: @escaping () -> Bool,
            mayRecordScreen: @escaping () -> Bool,
            askToRecordScreen: @escaping () -> Bool,
            locationStatus: @escaping @MainActor () -> PermissionAuthorization = { .notDetermined },
            askForLocation: @escaping @MainActor () -> Void = {},
            bluetoothStatus: @escaping @MainActor () -> PermissionAuthorization = { .notDetermined },
            askForBluetooth: @escaping @MainActor () -> Void = {},
            watchChanges: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { _ in }
        ) {
            self.isTrusted = isTrusted
            self.askForTrust = askForTrust
            self.mayRecordScreen = mayRecordScreen
            self.askToRecordScreen = askToRecordScreen
            self.locationStatus = locationStatus
            self.askForLocation = askForLocation
            self.bluetoothStatus = bluetoothStatus
            self.askForBluetooth = askForBluetooth
            self.watchChanges = watchChanges
        }

        /// macOS itself. The prompt option's key is the value of `kAXTrustedCheckOptionPrompt`, a global that Swift 6
        /// does not let concurrent code read.
        @MainActor public static var macOS: Calls {
            let rules = RuleAccess()
            return Calls(
                isTrusted: { AXIsProcessTrusted() },
                askForTrust: { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) },
                mayRecordScreen: { CGPreflightScreenCaptureAccess() },
                askToRecordScreen: { CGRequestScreenCaptureAccess() },
                locationStatus: { rules.locationStatus },
                askForLocation: { rules.askForLocation() },
                bluetoothStatus: { RuleAccess.bluetoothStatus },
                askForBluetooth: { rules.askForBluetooth() },
                watchChanges: { rules.onChange = $0 }
            )
        }
    }

    private let calls: Calls
    /// Called on the main thread when macOS reports a change of Location's or Bluetooth's answer (R7.b).
    public var onAuthorizationChange: (@MainActor () -> Void)?

    public init(calls: Calls = .macOS) {
        self.calls = calls
        calls.watchChanges { [weak self] in
            self?.onAuthorizationChange?()
        }
    }

    public func isGranted(_ permission: Permission) -> Bool {
        authorization(permission) == .granted
    }

    public func authorization(_ permission: Permission) -> PermissionAuthorization {
        switch permission {
        case .accessibility: calls.isTrusted() ? .granted : .notGranted
        case .screenRecording: calls.mayRecordScreen() ? .granted : .notGranted
        case .location: calls.locationStatus()
        case .bluetooth: calls.bluetoothStatus()
        }
    }

    /// macOS shows its prompt for Accessibility whenever NookBar is not trusted, and for Screen Recording, Location and
    /// Bluetooth only the first time; either way the answer comes later, so this returns the state as it is now.
    @discardableResult
    public func request(_ permission: Permission) -> Bool {
        NookBarLog.app.notice("Asked macOS for \(permission.rawValue, privacy: .public)")
        switch permission {
        case .accessibility: return calls.askForTrust()
        case .screenRecording: return calls.askToRecordScreen()
        case .location:
            calls.askForLocation()
            return isGranted(.location)
        case .bluetooth:
            calls.askForBluetooth()
            return isGranted(.bluetooth)
        }
    }
}

extension SystemPermissions {
    /// Automation of one app (PERM-07, RULE-14, ADR-FURL-2026-11-10-004): macOS's answer for sending Apple events to it,
    /// read without a prompt, and the request, which shows macOS's prompt and which NookBar makes only when the user
    /// presses Allow… on an AppleScript rule. This file holds the only `AEDeterminePermissionToAutomateTarget` of the
    /// shipped code; `PermissionBoundaryTests` keeps it so.
    public struct Automation: AutomationPermitting {
        /// macOS's call for the app with a bundle identifier, asking the user when the flag is true; tests replace it to
        /// count the calls and their flags.
        public typealias Determine = @Sendable (_ bundleIdentifier: String, _ askUser: Bool) -> Int32

        private let determine: Determine

        public init(determine: @escaping Determine = Automation.macOS) {
            self.determine = determine
        }

        /// macOS itself, for any event the app may be sent: it answers only for a running app, and with the flag set it
        /// shows its prompt when it has not asked yet and blocks until the user answers.
        public static let macOS: Determine = { bundleIdentifier, askUser in
            let target = NSAppleEventDescriptor(bundleIdentifier: bundleIdentifier)
            return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, askUser)
        }

        public func automation(of bundleIdentifier: String) -> AutomationState {
            AutomationState.of(status: determine(bundleIdentifier, false))
        }

        public func requestAutomation(of bundleIdentifier: String) -> AutomationState {
            NookBarLog.app.notice("Asked macOS for automation")
            return AutomationState.of(status: determine(bundleIdentifier, true))
        }
    }
}

/// Location and Bluetooth as macOS reports them to NookBar (R7 of slice 9). The location manager is made the first time
/// Location is read, which only a rule that needs it or the open Settings window does; making it shows no prompt. Asking
/// for Bluetooth means making a central manager, so one is made only on the user's press, and kept to hear the answer.
@MainActor
private final class RuleAccess: NSObject {
    private var location: CLLocationManager?
    private var bluetooth: CBCentralManager?
    private let delegate = AccessDelegate()
    var onChange: (@MainActor () -> Void)? {
        didSet {
            guard let handler = onChange else {
                delegate.onChange = nil
                return
            }
            delegate.onChange = { MainActor.assumeIsolated { handler() } }
        }
    }

    private var manager: CLLocationManager {
        if let location {
            return location
        }
        let made = CLLocationManager()
        made.delegate = delegate
        location = made
        return made
    }

    var locationStatus: PermissionAuthorization {
        switch manager.authorizationStatus {
        case .authorizedAlways: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    func askForLocation() {
        manager.requestWhenInUseAuthorization()
    }

    static var bluetoothStatus: PermissionAuthorization {
        switch CBManager.authorization {
        case .allowedAlways: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    func askForBluetooth() {
        guard bluetooth == nil else { return }
        bluetooth = CBCentralManager(delegate: delegate, queue: .main)
    }
}

/// The delegate of both managers, which macOS calls on the main thread: the location manager's thread and the central
/// manager's queue.
private final class AccessDelegate: NSObject, CLLocationManagerDelegate, CBCentralManagerDelegate, @unchecked Sendable {
    var onChange: (@Sendable () -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange?()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onChange?()
    }
}
