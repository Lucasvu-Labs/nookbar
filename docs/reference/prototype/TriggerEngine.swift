//
//  TriggerEngine.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Evaluates dynamic event triggers (App Lifecycle, Battery, Wi-Fi, Bluetooth)
//               and manages temporary RevealLeases to surface hidden items.
//               Enforces true 0.0% idle CPU behavior via native OS async notifications (no polling loops).
//

import Cocoa
import IOKit.ps
import CoreWLAN
import IOBluetooth

public enum TriggerEventType: String, Codable {
    case appLaunched = "appLaunched"
    case appTerminated = "appTerminated"
    case batteryLevelChanged = "batteryLevelChanged"
    case wifiSSIDChanged = "wifiSSIDChanged"
    case bluetoothDeviceConnected = "bluetoothDeviceConnected"
    case visualHashChanged = "visualHashChanged"
    case timeOfDay = "timeOfDay"
}

public struct TriggerEvent {
    public let type: TriggerEventType
    public let sourceIdentifier: String
    public let payload: [String: Any]
}

public struct TriggerRule: Identifiable, Codable {
    public var id: UUID
    public var name: String
    public var targetItemId: String
    public var eventType: TriggerEventType
    public var conditionOperator: String // "==", "<", ">", "contains"
    public var conditionValue: String
    public var revealDurationSeconds: TimeInterval
    public var isEnabled: Bool
}

public struct RevealLease: Identifiable {
    public let id: UUID
    public let targetItemId: String
    public let expirationDate: Date
    public let cleanupWorkItem: DispatchWorkItem
}

public final class TriggerEngine: NSObject, CWEventDelegate {
    public static let shared = TriggerEngine()
    
    private var rules: [TriggerRule] = []
    private var activeLeases: [RevealLease] = []
    private var powerRunLoopSource: CFRunLoopSource?
    private let queue = DispatchQueue(label: "com.lucasvulabs.furl.triggerengine")
    
    private override init() {
        super.init()
    }
    
    // MARK: - Start Listening (Function 1/12)
    /// Registers all asynchronous OS-level event sources without polling loops.
    public func startListening() {
        LoggerService.shared.log(level: .info, category: "TriggerEngine", message: "Starting async trigger event listeners (0.0% CPU idle mode).")
        
        registerAppLifecycleNotifications()
        registerBatteryNotifications()
        registerWiFiNotifications()
        registerBluetoothNotifications()
    }
    
    // MARK: - Stop Listening (Function 2/12)
    /// Unregisters all observers and invalidates system sources.
    public func stopListening() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        
        if let psSource = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), psSource, .commonModes)
            powerRunLoopSource = nil
        }
        
        try? CWWiFiClient.shared().stopMonitoringAllEvents()
        
        // Cancel all pending lease cleanup work items
        queue.async {
            for lease in self.activeLeases {
                lease.cleanupWorkItem.cancel()
            }
            self.activeLeases.removeAll()
        }
        
        LoggerService.shared.log(level: .info, category: "TriggerEngine", message: "Stopped all trigger listeners.")
    }
    
    // MARK: - Register App Lifecycle Notifications (Function 3/12)
    /// Observes NSWorkspace notifications for application launch and termination.
    public func registerAppLifecycleNotifications() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        
        wsCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier else { return }
            
            let event = TriggerEvent(type: .appLaunched, sourceIdentifier: bundleId, payload: ["name": app.localizedName ?? ""])
            self?.evaluate(event: event)
        }
        
        wsCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleId = app.bundleIdentifier else { return }
            
            let event = TriggerEvent(type: .appTerminated, sourceIdentifier: bundleId, payload: [:])
            self?.evaluate(event: event)
        }
    }
    
    // MARK: - Register Battery Notifications (Function 4/12)
    /// Registers an asynchronous IOKit Power Sources runloop source (no polling).
    public func registerBatteryNotifications() {
        let callback: IOPowerSourceCallbackType = { context in
            guard let context = context else { return }
            let engine = Unmanaged<TriggerEngine>.fromOpaque(context).takeUnretainedValue()
            engine.handlePowerSourceChanged()
        }
        
        let selfContext = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        if let source = IOPSNotificationCreateRunLoopSource(callback, selfContext)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            self.powerRunLoopSource = source
            LoggerService.shared.log(level: .info, category: "TriggerEngine", message: "IOKit PowerSource async observer installed.")
        }
    }
    
    private func handlePowerSourceChanged() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
        
        for source in sources {
            if let desc = IOPSGetPowerSourceDescription(snapshot, source).takeUnretainedValue() as? [String: Any] {
                let currentCapacity = desc[kIOPSCurrentCapacityKey] as? Int ?? 100
                let isCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
                
                let event = TriggerEvent(
                    type: .batteryLevelChanged,
                    sourceIdentifier: "battery",
                    payload: ["capacity": currentCapacity, "isCharging": isCharging]
                )
                self.evaluate(event: event)
            }
        }
    }
    
    // MARK: - Register Wi-Fi Notifications (Function 5/12)
    /// Adopts CWEventDelegate to monitor SSID changes asynchronously.
    public func registerWiFiNotifications() {
        let client = CWWiFiClient.shared()
        client.delegate = self
        do {
            try client.startMonitoringEvent(with: .ssidDidChange)
            LoggerService.shared.log(level: .info, category: "TriggerEngine", message: "CoreWLAN SSID async observer installed.")
        } catch {
            LoggerService.shared.log(level: .warning, category: "TriggerEngine", message: "Failed to start CoreWLAN monitoring: \(error.localizedDescription)")
        }
    }
    
    // CWEventDelegate Callback
    public func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        let ssid = CWWiFiClient.shared().interface(withName: interfaceName)?.ssid() ?? "Disconnected"
        let event = TriggerEvent(type: .wifiSSIDChanged, sourceIdentifier: "wifi", payload: ["ssid": ssid, "interface": interfaceName])
        evaluate(event: event)
    }
    
    // MARK: - Register Bluetooth Notifications (Function 6/12)
    /// Listens for IOBluetoothDevice connections asynchronously.
    public func registerBluetoothNotifications() {
        IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(handleBluetoothDeviceConnected(_:fromDevice:))
        )
    }
    
    @objc private func handleBluetoothDeviceConnected(_ notification: Any?, fromDevice device: IOBluetoothDevice?) {
        guard let device = device else { return }
        let name = device.nameOrAddress ?? "Unknown Device"
        let event = TriggerEvent(type: .bluetoothDeviceConnected, sourceIdentifier: device.addressString ?? "", payload: ["name": name])
        self.evaluate(event: event)
    }
    
    // MARK: - Evaluate Event (Function 7/12)
    /// Compares incoming system event against configured rules and executes actions on match.
    public func evaluate(event: TriggerEvent) {
        queue.async {
            let activeRules = self.rules.filter { $0.isEnabled && $0.eventType == event.type }
            for rule in activeRules {
                if self.isConditionSatisfied(rule: rule, event: event) {
                    self.executeAction(rule: rule)
                }
            }
        }
    }
    
    // MARK: - Condition Verification (Function 8/12)
    /// Checks whether rule predicate conditions (e.g. battery < 20 or SSID == "Office") hold true.
    public func isConditionSatisfied(rule: TriggerRule, event: TriggerEvent? = nil) -> Bool {
        switch rule.eventType {
        case .batteryLevelChanged:
            let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
            let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
            guard let first = sources.first,
                  let desc = IOPSGetPowerSourceDescription(snapshot, first).takeUnretainedValue() as? [String: Any],
                  let capacity = desc[kIOPSCurrentCapacityKey] as? Int else { return false }
            
            // Check charging state transition rule
            if rule.conditionValue.lowercased() == "charging" {
                let isCharging = (desc[kIOPSIsChargingKey] as? Bool) == true
                return isCharging
            }
            
            guard let targetValue = Int(rule.conditionValue) else { return false }
            let maxCap = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maxCap > 0 ? (capacity * 100 / maxCap) : capacity
            
            if rule.conditionOperator == "<" { return percent < targetValue }
            if rule.conditionOperator == "<=" { return percent <= targetValue }
            if rule.conditionOperator == "==" { return percent == targetValue }
            return false
            
        case .wifiSSIDChanged:
            let currentSSID = CWWiFiClient.shared().interface()?.ssid() ?? ""
            if rule.conditionOperator == "==" { return currentSSID == rule.conditionValue }
            if rule.conditionOperator == "!=" { return currentSSID != rule.conditionValue }
            return false
            
        case .appLaunched:
            let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == rule.conditionValue }
            return running
            
        case .bluetoothDeviceConnected:
            if let event = event, let deviceName = event.payload["name"] as? String {
                if rule.conditionValue.isEmpty { return true }
                return deviceName.localizedCaseInsensitiveContains(rule.conditionValue)
            }
            return true
            
        case .timeOfDay:
            let calendar = Calendar.current
            let now = Date()
            let hour = calendar.component(.hour, from: now)
            let minute = calendar.component(.minute, from: now)
            let currentFormatted = String(format: "%02d:%02d", hour, minute)
            return currentFormatted == rule.conditionValue
            
        default:
            return true
        }
    }
    
    // MARK: - Execute Action (Function 9/12)
    /// Promotes target item to visible zone and adds a temporary reveal lease.
    public func executeAction(rule: TriggerRule) {
        LoggerService.shared.log(level: .info, category: "TriggerEngine", message: "Rule '\(rule.name)' matched! Revealing item: \(rule.targetItemId)")
        addRevealLease(itemId: rule.targetItemId, duration: rule.revealDurationSeconds)
    }
    
    // MARK: - Add Reveal Lease (Function 10/12)
    /// Schedules a dedicated dispatch work item at (now + duration) without recurring polling.
    public func addRevealLease(itemId: String, duration: TimeInterval) {
        let leaseId = UUID()
        let expiration = Date().addingTimeInterval(duration)
        
        let cleanupItem = DispatchWorkItem { [weak self] in
            self?.removeRevealLease(leaseId: leaseId)
        }
        
        let lease = RevealLease(
            id: leaseId,
            targetItemId: itemId,
            expirationDate: expiration,
            cleanupWorkItem: cleanupItem
        )
        
        queue.async {
            self.activeLeases.append(lease)
            LayoutEngine.shared.temporarilyPromoteItemToVisible(itemId: itemId, duration: duration)
            DispatchQueue.global().asyncAfter(deadline: .now() + duration, execute: cleanupItem)
        }
    }
    
    // MARK: - Remove Reveal Lease (Function 11/12)
    /// Revokes an active lease and demotes item back to its configured zone.
    public func removeRevealLease(leaseId: UUID) {
        queue.async {
            if let index = self.activeLeases.firstIndex(where: { $0.id == leaseId }) {
                let lease = self.activeLeases.remove(at: index)
                lease.cleanupWorkItem.cancel()
                LayoutEngine.shared.demoteItemBackToOriginalZone(itemId: lease.targetItemId)
            }
        }
    }
    
    // MARK: - Cleanup Expired Leases (Function 12/12)
    /// Sweeps any leases whose work items have completed.
    public func cleanupExpiredLeases() {
        let now = Date()
        queue.async {
            let expired = self.activeLeases.filter { $0.expirationDate <= now }
            for lease in expired {
                LayoutEngine.shared.demoteItemBackToOriginalZone(itemId: lease.targetItemId)
            }
            self.activeLeases.removeAll { $0.expirationDate <= now }
        }
    }
}
