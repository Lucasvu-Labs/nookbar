//
//  DisplayNameResolver.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Resolves user-friendly display names for menu bar items from bundle identifiers,
//               AX titles, Info.plist metadata, and localized system service mappings.
//

import Cocoa

public enum SystemItemType: String {
    case controlCenter = "com.apple.controlcenter"
    case siri = "com.apple.Siri"
    case clock = "com.apple.menuextra.clock"
    case battery = "com.apple.menuextra.battery"
    case wifi = "com.apple.menuextra.wifi"
    case bluetooth = "com.apple.menuextra.bluetooth"
}

public final class DisplayNameResolver {
    public static let shared = DisplayNameResolver()
    
    // Known overrides for apps whose internal titles are cryptic
    private let knownAppOverrides: [String: String] = [
        "com.tinyspeck.slackmacgap": "Slack",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.google.Chrome": "Google Chrome",
        "io.tailscale.ipn.macsys": "Tailscale",
        "com.docker.docker": "Docker Desktop",
        "com.spotify.client": "Spotify",
        "com.raycast.macos": "Raycast",
        "com.1password.1password": "1Password"
    ]
    
    private init() {}
    
    // MARK: - Resolve Display Name (Function 1/2)
    /// Converts raw bundleId or AX title into a human-friendly application label.
    public func resolve(bundleId: String, axTitle: String?) -> String {
        // Priority 1: Direct hardcoded overrides
        if let override = knownAppOverrides[bundleId] {
            return override
        }
        
        // Priority 2: Informative AX title for modular system processes (e.g. Wi-Fi, Bluetooth, Battery in Control Center)
        if let title = axTitle, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if title != "Item" && title != "Status Item" && title != "Control Center" {
                return title
            }
        }
        
        // Priority 3: System service mapping
        if let sysType = SystemItemType(rawValue: bundleId) {
            return getLocalizedSystemName(itemType: sysType)
        }
        
        // Priority 4: Look up localized name from running applications
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        if let first = running.first, let localizedName = first.localizedName, !localizedName.isEmpty {
            return localizedName
        }
        
        // Priority 5: Extract trailing component from reverse domain (e.g. "com.obdev.LittleSnitch" -> "LittleSnitch")
        let components = bundleId.split(separator: ".")
        if let last = components.last, !last.isEmpty {
            return String(last)
        }
        
        return "Unknown Menu Item"
    }
    
    // MARK: - Localized System Name (Function 2/2)
    /// Returns localized friendly strings for Apple system menu extras.
    public func getLocalizedSystemName(itemType: SystemItemType) -> String {
        switch itemType {
        case .controlCenter:
            return NSLocalizedString("Control Center", comment: "System Control Center menu bar item")
        case .siri:
            return NSLocalizedString("Siri", comment: "Siri menu bar item")
        case .clock:
            return NSLocalizedString("Clock", comment: "Clock menu bar item")
        case .battery:
            return NSLocalizedString("Battery", comment: "Battery status item")
        case .wifi:
            return NSLocalizedString("Wi-Fi", comment: "Wi-Fi network status item")
        case .bluetooth:
            return NSLocalizedString("Bluetooth", comment: "Bluetooth status item")
        }
    }
}
