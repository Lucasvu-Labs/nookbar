//
//  GlobalSpacingManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Adjusts system-wide menu bar item spacing and selection padding by writing
//               NSStatusItemSpacing and NSStatusItemSelectionPadding to kCFPreferencesAnyApplication.
//

import Cocoa

public final class GlobalSpacingManager {
    public static let shared = GlobalSpacingManager()
    
    public static let spacingKey = "NSStatusItemSpacing"
    public static let paddingKey = "NSStatusItemSelectionPadding"
    
    private init() {}
    
    // MARK: - Apply Custom Spacing (Function 1/4)
    /// Writes custom spacing (e.g. 8pt vs default 16pt) and selection padding to global preferences.
    public func applyCustomSpacing(itemSpacing: Int, itemPadding: Int) {
        SystemPreferencesWriter.shared.setValue(key: GlobalSpacingManager.spacingKey, value: itemSpacing)
        SystemPreferencesWriter.shared.setValue(key: GlobalSpacingManager.paddingKey, value: itemPadding)
        
        AppConfiguration.shared.customItemSpacing = itemSpacing
        AppConfiguration.shared.customItemPadding = itemPadding
        AppConfiguration.shared.saveToDefaults()
        
        LoggerService.shared.log(
            level: .info,
            category: "SpacingManager",
            message: "Applied custom status item spacing: \(itemSpacing)pt, padding: \(itemPadding)pt."
        )
    }
    
    // MARK: - Restore Default Spacing (Function 2/4)
    /// Deletes the custom spacing keys from kCFPreferencesAnyApplication, reverting macOS to default.
    public func restoreDefaultSpacing() {
        SystemPreferencesWriter.shared.removeValue(key: GlobalSpacingManager.spacingKey)
        SystemPreferencesWriter.shared.removeValue(key: GlobalSpacingManager.paddingKey)
        
        AppConfiguration.shared.customItemSpacing = 16
        AppConfiguration.shared.customItemPadding = 8
        AppConfiguration.shared.saveToDefaults()
        
        LoggerService.shared.log(level: .info, category: "SpacingManager", message: "Restored system default status item spacing.")
    }
    
    // MARK: - Read Current Spacing (Function 3/4)
    /// Reads currently configured NSStatusItemSpacing and NSStatusItemSelectionPadding values.
    public func readCurrentSpacing() -> (itemSpacing: Int?, itemPadding: Int?) {
        let spacing = SystemPreferencesWriter.shared.getValue(key: GlobalSpacingManager.spacingKey) as? Int
        let padding = SystemPreferencesWriter.shared.getValue(key: GlobalSpacingManager.paddingKey) as? Int
        return (spacing, padding)
    }
    
    // MARK: - Check Reboot / Restart Required (Function 4/4)
    /// Notes whether apps or SystemUIServer need restart for spacing changes to apply globally.
    public func isRebootRequiredForSpacing() -> Bool {
        // In macOS 14+, new applications pick up the preference immediately upon launch.
        // Already-running applications or Control Center require restart or user logout/login.
        return true
    }
}
