//
//  LaunchAtLoginManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: App Layer
//  Description: Manages system auto-launch on boot / user login using modern macOS 13+ SMAppService
//               APIs, handling authorization states, registration, and deep-linking to Login Items settings.
//

import Cocoa
import ServiceManagement

public enum LaunchAtLoginStatus {
    case enabled
    case disabled
    case requiresApproval
    case notFound
}

public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()
    
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var currentStatus: LaunchAtLoginStatus = .disabled
    
    private init() {
        refreshStatus()
    }
    
    // MARK: - Refresh Status (Function 1/4)
    /// Reads SMAppService.mainApp.status to update observable state.
    public func refreshStatus() {
        if #available(macOS 13.0, *) {
            let service = SMAppService.mainApp
            switch service.status {
            case .enabled:
                self.isEnabled = true
                self.currentStatus = .enabled
            case .requiresApproval:
                self.isEnabled = false
                self.currentStatus = .requiresApproval
            case .notFound:
                self.isEnabled = false
                self.currentStatus = .notFound
            default:
                self.isEnabled = false
                self.currentStatus = .disabled
            }
        } else {
            // Legacy fallback using SMLoginItemSetEnabled
            self.isEnabled = false
            self.currentStatus = .disabled
        }
    }
    
    // MARK: - Set Launch At Login (Function 2/4)
    /// Registers or unregisters Furl with the macOS login item service.
    public func setLaunchAtLogin(enabled: Bool) throws {
        if #available(macOS 13.0, *) {
            let service = SMAppService.mainApp
            if enabled {
                try service.register()
                LoggerService.shared.log(level: .info, category: "LaunchAtLogin", message: "Registered Furl with SMAppService.")
            } else {
                try service.unregister()
                LoggerService.shared.log(level: .info, category: "LaunchAtLogin", message: "Unregistered Furl from SMAppService.")
            }
            refreshStatus()
        }
    }
    
    // MARK: - Toggle Status (Function 3/4)
    /// Convenience helper to toggle launch-at-login state from SwiftUI Toggle.
    public func toggle() {
        do {
            try setLaunchAtLogin(enabled: !isEnabled)
        } catch {
            LoggerService.shared.log(
                level: .error,
                category: "LaunchAtLogin",
                message: "Failed to toggle SMAppService: \(error.localizedDescription)"
            )
            refreshStatus()
        }
    }
    
    // MARK: - Open Login Items Settings (Function 4/4)
    /// Deep-links to System Settings > General > Login Items if user approval is required.
    public func openLoginItemsSettings() {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
        } else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
