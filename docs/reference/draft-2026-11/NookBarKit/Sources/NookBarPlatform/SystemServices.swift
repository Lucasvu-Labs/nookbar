import AppKit
import Carbon.HIToolbox
import CoreBluetooth
import CoreLocation
import CoreWLAN
import Darwin
import IOBluetooth
import IOKit.ps
import NookBarCore
import ObjectiveC.runtime
import ServiceManagement
import os

/// Global shortcuts through Carbon's RegisterEventHotKey, which answers fast and needs no permission (SEARCH-08).
@MainActor
public final class CarbonHotKeys: HotKeyRegistering {
    /// "FURL", so Furl's shortcuts are told apart from other apps' in the event.
    private static let signature: OSType = 0x4655_524C
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: @MainActor () -> Void] = [:]
    private var handler: EventHandlerRef?

    public init() {}

    public func register(_ hotKey: HotKey, id: UInt32, action: @escaping @MainActor () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotKey.keyCode, hotKey.modifiers.rawValue, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            FurlLog.hotKeys.error("Could not register \(hotKey.displayText, privacy: .public): \(status)")
            return false
        }
        references[id] = reference
        actions[id] = action
        return true
    }

    public func unregisterAll() {
        for id in Array(references.keys) { unregister(id) }
    }

    private func unregister(_ id: UInt32) {
        if let reference = references.removeValue(forKey: id) { UnregisterEventHotKey(reference) }
        actions[id] = nil
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                guard status == noErr else { return status }
                let keys = Unmanaged<CarbonHotKeys>.fromOpaque(context).takeUnretainedValue()
                // The application event target delivers on the main thread.
                MainActor.assumeIsolated { keys.actions[hotKeyID.id]?() }
                return noErr
            }, 1, &spec, context, &handler)
    }
}

/// App, power, Wi-Fi and Bluetooth changes, each from the system's own notifications (spec section 4.6).
@MainActor
public final class SystemRuleEvents: NSObject, RuleEventSource {
    private var handler: (@MainActor (RuleEvent) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private var wifi: CWWiFiClient?
    private var bluetooth: IOBluetoothUserNotification?

    public override init() {}

    public func start(watchingBluetooth: Bool, _ handler: @escaping @MainActor (RuleEvent) -> Void) {
        stop()
        self.handler = handler
        let center = NSWorkspace.shared.notificationCenter
        let kinds: [(Notification.Name, @Sendable (String) -> RuleEvent)] = [
            (NSWorkspace.didLaunchApplicationNotification, RuleEvent.appLaunched),
            (NSWorkspace.didTerminateApplicationNotification, RuleEvent.appQuit),
            (NSWorkspace.didActivateApplicationNotification, RuleEvent.appActivated),
        ]
        for (name, event) in kinds {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard let id = app?.bundleIdentifier else { return }
                    MainActor.assumeIsolated { self?.handler?(event(id)) }
                })
        }

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(
            { context in
                guard let context else { return }
                let events = Unmanaged<SystemRuleEvents>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { events.reportPower() }
            }, context)?.takeRetainedValue()
        {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        reportPower()

        let client = CWWiFiClient.shared()
        client.delegate = self
        try? client.startMonitoringEvent(with: .ssidDidChange)
        wifi = client
        reportWiFi()

        if watchingBluetooth {
            bluetooth = IOBluetoothDevice.register(
                forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        }
    }

    public func stop() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
        try? wifi?.stopMonitoringAllEvents()
        wifi?.delegate = nil
        wifi = nil
        bluetooth?.unregister()
        bluetooth = nil
        handler = nil
    }

    private func reportPower() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
        var percent: Int?
        for source in sources {
            guard
                let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue()
                    as? [String: Any],
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            percent = current * 100 / maximum
        }
        let providing = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        handler?(.power(batteryPercent: percent, onAdapter: providing == kIOPSACPowerValue))
    }

    private func reportWiFi() {
        handler?(.wifi(ssid: wifi?.interface()?.ssid()))
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let name = device.name else { return }
        handler?(.bluetoothConnected(name: name))
    }
}

extension SystemRuleEvents: CWEventDelegate {
    /// CoreWLAN calls this on its own queue.
    nonisolated public func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in self.reportWiFi() }
    }
}

/// Runs a rule's shell command with zsh; anything but a clean exit within the time limit counts as false (RULE-07).
/// zsh reads no startup files and the command gets a fixed environment, so neither a `~/.zshenv` nor a `PATH` or
/// `ZDOTDIR` that another program set runs its own code under an approved command (ADR-FURL-2026-10-22-006).
public struct ShellScriptRunner: ScriptRunning {
    /// Where commands find their tools: the system's own folders, so other tools need their full path.
    static let searchPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    public init() {}

    @concurrent
    public func run(_ command: String, timeout: Duration) async -> Bool {
        let process = Self.makeProcess(command: command)
        do {
            try process.run()
        } catch {
            FurlLog.rules.error("A rule's script did not start: \(error.localizedDescription, privacy: .public)")
            return false
        }
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline {
                process.terminate()
                FurlLog.rules.info("A rule's script ran out of time")
                return false
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return process.terminationStatus == 0
    }

    /// The process for `command`, not started yet. `-f` keeps zsh from reading `.zshenv` and every other startup
    /// file except the system's `/etc/zshenv`.
    static func makeProcess(command: String) -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-f", "-c", command]
        process.environment = environment()
        if let home = process.environment?["HOME"] { process.currentDirectoryURL = URL(filePath: home) }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    /// Only what commands commonly need, none of it inherited from Furl: the fixed search path, the user's home
    /// and name from the user database, and a UTF-8 locale.
    static func environment() -> [String: String] {
        var environment = ["PATH": searchPath, "LANG": "en_US.UTF-8"]
        if let entry = getpwuid(getuid()) {
            environment["HOME"] = String(cString: entry.pointee.pw_dir)
            environment["USER"] = String(cString: entry.pointee.pw_name)
            environment["LOGNAME"] = environment["USER"]
        }
        return environment
    }
}

/// `NSStatusItemSpacing` and `NSStatusItemSelectionPadding` in the global domain (spec section 4.8). Apps read
/// them when they start, so a change shows after they restart or after logging out.
public struct SystemSpacingPreferences: SpacingPreferences {
    static let spacingKey = "NSStatusItemSpacing"
    static let paddingKey = "NSStatusItemSelectionPadding"

    public init() {}

    public func current() -> (spacing: Int?, padding: Int?) {
        (Self.read(Self.spacingKey), Self.read(Self.paddingKey))
    }

    public func apply(spacing: Int?, padding: Int?) throws {
        Self.write(Self.spacingKey, spacing)
        Self.write(Self.paddingKey, padding)
        guard CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        else { throw CocoaError(.fileWriteUnknown) }
    }

    private static func read(_ key: String) -> Int? {
        CFPreferencesCopyValue(
            key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Int
    }

    private static func write(_ key: String, _ value: Int?) {
        CFPreferencesSetValue(
            key as CFString, value.map { $0 as CFNumber }, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost)
    }
}

/// Privacy permissions as macOS reports them, and the way to each one's pane in System Settings.
public final class SystemPermissions: PermissionChecking, @unchecked Sendable {
    /// Created on the main thread when first needed; CoreLocation and CoreBluetooth prompt through them.
    @MainActor private var location: CLLocationManager?
    @MainActor private var bluetooth: CBCentralManager?

    public init() {}

    public func state(of permission: Permission) -> PermissionState {
        switch permission {
        case .accessibility:
            AXIsProcessTrusted() ? .granted : .denied
        case .screenRecording:
            CGPreflightScreenCaptureAccess() ? .granted : .denied
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .authorizedAlways: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        case .bluetooth:
            switch CBManager.authorization {
            case .allowedAlways: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        }
    }

    public func request(_ permission: Permission) {
        switch permission {
        case .accessibility:
            // The literal is kAXTrustedCheckOptionPrompt; the imported global is a mutable C var Swift 6 rejects.
            let granted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            if !granted { openSettings(for: .accessibility) }
        case .screenRecording:
            let granted = CGRequestScreenCaptureAccess()
            if !granted { openSettings(for: .screenRecording) }
        case .location:
            if CLLocationManager().authorizationStatus == .notDetermined {
                Task { @MainActor in
                    let manager = self.location ?? CLLocationManager()
                    self.location = manager
                    manager.requestAlwaysAuthorization()
                }
            } else if state(of: .location) != .granted {
                openSettings(for: .location)
            }
        case .bluetooth:
            if CBManager.authorization == .notDetermined {
                Task { @MainActor in
                    if self.bluetooth == nil { self.bluetooth = CBCentralManager(delegate: nil, queue: nil) }
                }
            } else if state(of: .bluetooth) != .granted {
                openSettings(for: .bluetooth)
            }
        }
    }

    public func openSettings(for permission: Permission) {
        let anchor =
            switch permission {
            case .accessibility: "Privacy_Accessibility"
            case .screenRecording: "Privacy_ScreenCapture"
            case .location: "Privacy_LocationServices"
            case .bluetooth: "Privacy_Bluetooth"
            }
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else { return }
        Task { @MainActor in NSWorkspace.shared.open(url) }
    }
}

/// Opening Furl at login through the system's own login items.
public struct SystemLoginItem: LoginItemManaging {
    public init() {}

    public func isEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

/// Conceals and reveals third-party status items on macOS 27+ through `MenuBarClientCore`'s
/// `MBAssessmentModeConfiguration` and `MBAssessmentModeAssertion` when `MenuBarAgent` hosts status items in a
/// single shared window per display. On macOS 14–26 where `MenuBarClientCore` is absent, `isAvailable` is `false`
/// and `MenuBarController` falls back to expanding its `NSStatusItem` dividers.
@MainActor
public final class SystemStatusItemConcealer: StatusItemConcealing {
    private static let loadedFramework: Bool = {
        let path = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
        _ = dlopen(path, RTLD_LAZY)
        return NSClassFromString("MBAssessmentModeConfiguration") != nil
            && NSClassFromString("MBAssessmentModeAssertion") != nil
    }()

    public var isAvailable: Bool { Self.loadedFramework }
    public private(set) var concealedBundleIDs: Set<String> = []
    private var activeAssertion: AnyObject?

    public init() {}

    public func apply(concealed: Set<String>, knownBundles: Set<String>) {
        guard isAvailable else { return }
        guard !concealed.isEmpty else {
            invalidate()
            return
        }
        guard concealed != concealedBundleIDs || activeAssertion == nil else { return }
        concealedBundleIDs = concealed

        var runningBundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        runningBundles.formUnion(knownBundles)
        runningBundles.insert("com.lucasvu-labs.nookbar")
        if let mainBundle = Bundle.main.bundleIdentifier {
            runningBundles.insert(mainBundle)
        }
        // Always include every Apple system agent/UI process so MenuBarAgent never hides system menu extras.
        let appleSystemBundles: [String] = [
            "com.apple.controlcenter",
            "com.apple.MenuBarAgent",
            "com.apple.systemuiserver",
            "com.apple.WindowManager",
            "com.apple.Spotlight",
            "com.apple.Siri",
            "com.apple.TextInputMenuAgent",
            "com.apple.TextInputSwitcher",
            "com.apple.wifi.WiFiAgent",
            "com.apple.AirPlayUIAgent",
            "com.apple.notificationcenterui",
            "com.apple.finder",
            "com.apple.dock",
            "com.apple.loginwindow",
        ]
        runningBundles.formUnion(appleSystemBundles)
        for bundle in Array(runningBundles) {
            if bundle.hasSuffix(".debug") {
                runningBundles.insert(String(bundle.dropLast(".debug".count)))
            } else {
                runningBundles.insert(bundle + ".debug")
            }
        }
        let allowedBundles = Array(runningBundles.subtracting(concealed)).sorted()

        guard
            let configClass: AnyClass = NSClassFromString("MBAssessmentModeConfiguration"),
            let assertionClass: AnyClass = NSClassFromString("MBAssessmentModeAssertion"),
            let configMeta: AnyClass = object_getClass(configClass),
            let assertionMeta: AnyClass = object_getClass(assertionClass)
        else { return }

        let allocSel = NSSelectorFromString("alloc")
        let initConfigSel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
        let initSel = NSSelectorFromString("init")
        let activateSel = NSSelectorFromString("activateWithConfiguration:completionHandler:")

        guard
            let allocConfigImp = class_getMethodImplementation(configMeta, allocSel),
            let initConfigImp = class_getMethodImplementation(configClass, initConfigSel),
            let allocAssertionImp = class_getMethodImplementation(assertionMeta, allocSel),
            let initAssertionImp = class_getMethodImplementation(assertionClass, initSel),
            let activateImp = class_getMethodImplementation(assertionClass, activateSel)
        else { return }

        typealias AllocFn = @convention(c) (AnyObject, Selector) -> UnsafeMutableRawPointer?
        typealias InitConfigFn =
            @convention(c) (
                UnsafeMutableRawPointer, Selector, NSArray, NSArray
            ) -> UnsafeMutableRawPointer?
        typealias InitFn = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?

        let allocConfig = unsafeBitCast(allocConfigImp, to: AllocFn.self)
        let initConfig = unsafeBitCast(initConfigImp, to: InitConfigFn.self)
        guard
            let rawConfigAlloc = allocConfig(configClass as AnyObject, allocSel),
            let rawConfig = initConfig(
                rawConfigAlloc, initConfigSel, ConcealedBundlesPlanner.allSystemItems as NSArray,
                allowedBundles as NSArray)
        else { return }
        let config = Unmanaged<AnyObject>.fromOpaque(rawConfig).takeRetainedValue()

        let allocAssertion = unsafeBitCast(allocAssertionImp, to: AllocFn.self)
        let initAssertion = unsafeBitCast(initAssertionImp, to: InitFn.self)
        guard
            let rawAssertionAlloc = allocAssertion(assertionClass as AnyObject, allocSel),
            let rawAssertion = initAssertion(rawAssertionAlloc, initSel)
        else { return }
        let assertion = Unmanaged<AnyObject>.fromOpaque(rawAssertion).takeRetainedValue()

        let previousAssertion = activeAssertion
        activeAssertion = assertion

        typealias CompletionBlock = @convention(block) (NSError?) -> Void
        let completion: CompletionBlock = { error in
            if let error {
                FurlLog.menuBar.error(
                    "Status item concealer failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        let blockObj = unsafeBitCast(completion, to: AnyObject.self)
        typealias ActivateFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> Void
        let activate = unsafeBitCast(activateImp, to: ActivateFn.self)
        activate(assertion, activateSel, config, blockObj)

        if let previousAssertion {
            Self.invalidateAssertion(previousAssertion)
        }
    }

    public func invalidate() {
        concealedBundleIDs = []
        guard let previous = activeAssertion else { return }
        activeAssertion = nil
        Self.invalidateAssertion(previous)
    }

    private static func invalidateAssertion(_ assertion: AnyObject) {
        let invalidateSel = NSSelectorFromString("invalidate")
        guard let cls: AnyClass = object_getClass(assertion),
            let imp = class_getMethodImplementation(cls, invalidateSel)
        else { return }
        typealias InvalidateFn = @convention(c) (AnyObject, Selector) -> Void
        let fn = unsafeBitCast(imp, to: InvalidateFn.self)
        fn(assertion, invalidateSel)
    }
}
