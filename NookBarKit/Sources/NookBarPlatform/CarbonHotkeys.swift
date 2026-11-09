import Carbon.HIToolbox
import Foundation
import NookBarCore

/// NookBar's global shortcuts through Carbon's hotkeys (SEARCH-01, SEARCH-05, SEARCH-10, PERM-06, D2): no event tap, no
/// key monitor and no permission (S0, G8). Each shortcut is registered without `kEventHotKeyExclusive`, so another
/// app's shortcut with the same keys never makes NookBar's fail; one handler on the app's event target turns a press
/// into its ID and the event's time stamp.
@MainActor
public final class CarbonHotkeys: HotkeyRegistering {
    /// 'NOOK', the signature of NookBar's hotkey IDs, as `SyntheticEvent.tag` is for its mouse events.
    public static let signature: OSType = 0x4E4F_4F4B
    /// No option: a shared registration (R1.d).
    public static let options = OptionBits(kEventHotKeyNoOptions)

    public var onPress: ((UInt32, Double) -> Void)?
    private var references: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?

    public init() {}

    /// An adapter that goes away takes its shortcuts and its handler with it, so that Carbon never calls into freed
    /// memory.
    isolated deinit {
        unregisterAll()
        if let handler {
            RemoveEventHandler(handler)
        }
    }

    public func register(_ combo: KeyCombo, id: UInt32) -> Int32 {
        // Without the handler no press would arrive: its status is the registration's, so the row says why.
        let installed = installHandler()
        guard installed == noErr else { return installed }
        unregister(id)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers.rawValue, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), Self.options, &reference)
        if status == noErr, let reference {
            references[id] = reference
        }
        return status
    }

    public func unregister(_ id: UInt32) {
        if let reference = references.removeValue(forKey: id) {
            UnregisterEventHotKey(reference)
        }
    }

    public func unregisterAll() {
        for id in Array(references.keys) {
            unregister(id)
        }
    }

    /// Seconds since the system started, the clock of a hotkey event's time stamp.
    public var now: Double {
        GetCurrentEventTime()
    }

    /// The enabled macOS shortcuts, such as Spotlight's, that `CopySymbolicHotKeys` lists (SEARCH-10, R8.c).
    public func systemShortcuts() -> [KeyCombo] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let array = list?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        return array.compactMap { entry in
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                let code = (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                let flags = (entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value
            else { return nil }
            let modifiers = KeyModifiers(rawValue: flags).intersection([.command, .shift, .option, .control])
            return KeyCombo(keyCode: code, modifiers: modifiers)
        }
    }

    /// The one handler for `kEventHotKeyPressed` on the app's event target; Carbon calls it on the main thread. Its
    /// status, `noErr` once installed.
    private func installHandler() -> OSStatus {
        guard handler == nil else { return noErr }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotkey = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hotkey)
                guard status == noErr, hotkey.signature == CarbonHotkeys.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let time = GetEventTime(event)
                let hotkeys = Unmanaged<CarbonHotkeys>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    hotkeys.onPress?(hotkey.id, time)
                }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
