//
//  SystemPreferencesWriter.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Writes and synchronizes global system preferences via CoreFoundation CFPreferences APIs,
//               targeting kCFPreferencesAnyApplication and specific system domains.
//

import Cocoa
import CoreFoundation

public final class SystemPreferencesWriter {
    public static let shared = SystemPreferencesWriter()
    
    private init() {}
    
    // MARK: - Set Value (Function 1/4)
    /// Writes a value to the specified CFPreferences domain for current user and any host.
    public func setValue(key: String, value: Any, domain: String = kCFPreferencesAnyApplication as String) {
        let cfKey = key as CFString
        let cfDomain = domain as CFString
        let cfValue = value as CFPropertyList
        
        CFPreferencesSetValue(
            cfKey,
            cfValue,
            cfDomain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        
        _ = synchronize(domain: domain)
        LoggerService.shared.log(level: .debug, category: "PreferencesWriter", message: "Wrote \(key)=\(value) to domain: \(domain)")
    }
    
    // MARK: - Get Value (Function 2/4)
    /// Copies a value from the specified CFPreferences domain.
    public func getValue(key: String, domain: String = kCFPreferencesAnyApplication as String) -> Any? {
        let cfKey = key as CFString
        let cfDomain = domain as CFString
        
        guard let value = CFPreferencesCopyValue(
            cfKey,
            cfDomain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) else {
            return nil
        }
        
        return value as Any
    }
    
    // MARK: - Remove Value (Function 3/4)
    /// Deletes a key from the target preferences domain.
    public func removeValue(key: String, domain: String = kCFPreferencesAnyApplication as String) {
        let cfKey = key as CFString
        let cfDomain = domain as CFString
        
        CFPreferencesSetValue(
            cfKey,
            nil,
            cfDomain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        
        _ = synchronize(domain: domain)
        LoggerService.shared.log(level: .debug, category: "PreferencesWriter", message: "Removed \(key) from domain: \(domain)")
    }
    
    // MARK: - Synchronize (Function 4/4)
    /// Flushes cached preferences to disk.
    public func synchronize(domain: String = kCFPreferencesAnyApplication as String) -> Bool {
        let cfDomain = domain as CFString
        return CFPreferencesSynchronize(
            cfDomain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
    }
}
