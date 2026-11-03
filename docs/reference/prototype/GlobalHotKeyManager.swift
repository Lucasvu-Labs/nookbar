//
//  GlobalHotKeyManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Manages system-wide keyboard shortcuts using Carbon RegisterEventHotKey APIs.
//               Enables instant triggers for toggling the hidden bar and summoning Quick Search.
//

import Cocoa
import Carbon

public struct KeyCombo: Equatable {
    public let keyCode: UInt32
    public let carbonModifiers: UInt32
    
    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }
}

public struct HotKeyID: Hashable {
    public let signature: OSType
    public let id: UInt32
}

public final class GlobalHotKeyManager {
    public static let shared = GlobalHotKeyManager()
    
    private var handlers: [HotKeyID: () -> Void] = [:]
    private var hotKeyRefs: [HotKeyID: EventHotKeyRef] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var nextHotKeyId: UInt32 = 1
    
    private init() {
        installCarbonEventHandler()
    }
    
    // MARK: - Install Carbon Handler
    private func installCarbonEventHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        
        let callback: EventHandlerUPP = { (handler, event, refcon) -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            return GlobalHotKeyManager.shared.carbonDispatcherCallback(handler: handler!, event: event)
        }
        
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &eventHandlerRef)
    }
    
    // MARK: - Register Default HotKeys (Function 1/5)
    /// Registers default shortcuts:
    /// - Cmd + Shift + H: Toggle Hidden Menu Bar Zone
    /// - Cmd + Shift + Space: Open Quick Search Palette
    public func registerDefaultHotKeys() {
        // Cmd + Shift + H (Key code 4 for 'H', cmdKey | shiftKey)
        let toggleCombo = KeyCombo(keyCode: 4, carbonModifiers: UInt32(cmdKey | shiftKey))
        _ = register(keyCombo: toggleCombo) {
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.toggleHiddenZone()
            }
        }
        
        // Cmd + Shift + Space (Key code 49 for 'Space', cmdKey | shiftKey)
        let searchCombo = KeyCombo(keyCode: 49, carbonModifiers: UInt32(cmdKey | shiftKey))
        _ = register(keyCombo: searchCombo) {
            DispatchQueue.main.async {
                QuickSearchPalette.shared.present()
            }
        }
        
        LoggerService.shared.log(level: .info, category: "HotKeys", message: "Default hotkeys registered.")
    }
    
    // MARK: - Register HotKey (Function 2/5)
    /// Registers a custom Carbon HotKey and stores its execution closure.
    public func register(keyCombo: KeyCombo, action: @escaping () -> Void) -> HotKeyID {
        let hotKeyID = EventHotKeyID(signature: OSType(0x4655524C), id: nextHotKeyId) // "FURL"
        let internalId = HotKeyID(signature: hotKeyID.signature, id: hotKeyID.id)
        nextHotKeyId += 1
        
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCombo.keyCode,
            keyCombo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        
        if status == noErr, let ref = hotKeyRef {
            handlers[internalId] = action
            hotKeyRefs[internalId] = ref
            LoggerService.shared.log(level: .debug, category: "HotKeys", message: "Registered hotkey ID: \(internalId.id)")
        } else {
            LoggerService.shared.log(level: .error, category: "HotKeys", message: "Failed to register hotkey. Status: \(status)")
        }
        
        return internalId
    }
    
    // MARK: - Unregister HotKey (Function 3/5)
    /// Unregisters an active hotkey by its HotKeyID.
    public func unregister(id: HotKeyID) {
        if let ref = hotKeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
            handlers.removeValue(forKey: id)
            LoggerService.shared.log(level: .debug, category: "HotKeys", message: "Unregistered hotkey ID: \(id.id)")
        }
    }
    
    // MARK: - Unregister All HotKeys (Function 4/5)
    /// Cleans up all hotkeys on application quit.
    public func unregisterAllHotKeys() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        handlers.removeAll()
        LoggerService.shared.log(level: .info, category: "HotKeys", message: "Unregistered all hotkeys.")
    }
    
    // MARK: - Carbon Dispatcher Callback (Function 5/5)
    /// Receives OS-level Carbon hotkey events and executes the associated closure.
    public func carbonDispatcherCallback(handler: EventHandlerCallRef, event: EventRef) -> OSStatus {
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        
        guard status == noErr else { return status }
        
        let internalId = HotKeyID(signature: hotKeyID.signature, id: hotKeyID.id)
        if let action = handlers[internalId] {
            action()
            return noErr
        }
        
        return OSStatus(eventNotHandledErr)
    }
}
