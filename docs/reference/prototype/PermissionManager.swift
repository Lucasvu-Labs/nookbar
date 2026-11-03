//
//  PermissionManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: App Layer
//  Description: Verifies and requests macOS system permissions including Accessibility
//               (AXIsProcessTrusted) and Screen Recording (CGPreflightScreenCaptureAccess).
//

import Cocoa
import ApplicationServices
import CoreGraphics
import CoreLocation

public enum SystemSettingsPane: String {
    case accessibility = "Privacy_Accessibility"
    case screenCapture = "Privacy_ScreenCapture"
    case location = "Privacy_LocationServices"
}

public final class PermissionManager {
    public static let shared = PermissionManager()
    
    private init() {}
    
    // MARK: - Accessibility Check (Function 1/5)
    /// Checks whether Furl has been granted Accessibility privileges without showing a prompt.
    /// Required for querying AXUIElement menu bar hierarchy and simulating mouse drag events.
    public func hasAccessibilityPermission() -> Bool {
        // kAXTrustedCheckOptionPrompt: false queries status without popping system modal dialog
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        let isTrusted = AXIsProcessTrustedWithOptions(options)
        return isTrusted
    }
    
    // MARK: - Accessibility Request (Function 2/5)
    /// Explicitly prompts the macOS system dialog asking the user to grant Accessibility permissions
    /// in System Settings > Privacy & Security > Accessibility.
    public func requestAccessibilityPermission() -> Bool {
        // kAXTrustedCheckOptionPrompt: true prompts system authorization dialog if not already granted
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let isTrusted = AXIsProcessTrustedWithOptions(options)
        
        if !isTrusted {
            LoggerService.shared.log(
                level: .info,
                category: "Permissions",
                message: "Accessibility prompt presented to user. Awaiting authorization in System Settings."
            )
        }
        return isTrusted
    }
    
    // MARK: - Screen Recording Check (Function 3/5)
    /// Checks whether Furl has Screen Recording privileges without triggering a prompt.
    /// Screen Recording is used exclusively by ScreenScraperService for calculating perceptual hashes (pHash)
    /// of menu bar items to detect visual state changes (e.g. syncing spinner, mute status).
    public func hasScreenRecordingPermission() -> Bool {
        // CGPreflightScreenCaptureAccess is available in macOS 11.0+
        return CGPreflightScreenCaptureAccess()
    }
    
    // MARK: - Screen Recording Request (Function 4/5)
    /// Triggers system request for Screen Recording authorization if not already granted.
    public func requestScreenRecordingPermission() -> Bool {
        let granted = CGRequestScreenCaptureAccess()
        if !granted {
            LoggerService.shared.log(
                level: .info,
                category: "Permissions",
                message: "Screen capture permission not granted. Prompting user to enable in System Settings."
            )
            openSystemSettings(pane: .screenCapture)
        }
        return granted
    }
    
    // MARK: - Location Services Check (for Wi-Fi SSID queries on macOS 14+)
    public func hasLocationPermission() -> Bool {
        let status = CLLocationManager().authorizationStatus
        return status == .authorizedAlways || status == .authorized
    }
    
    // MARK: - Open System Settings (Function 5/5)
    /// Deep-links directly to the appropriate Privacy & Security pane in macOS System Settings.
    public func openSystemSettings(pane: SystemSettingsPane) {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)"
        guard let url = URL(string: urlString) else { return }
        
        NSWorkspace.shared.open(url)
        LoggerService.shared.log(
            level: .info,
            category: "Permissions",
            message: "Opened System Settings URL: \(urlString)"
        )
    }
}
