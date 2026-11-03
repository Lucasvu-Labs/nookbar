//
//  AppConfiguration.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: App Layer
//  Description: Manages application configuration, user preferences, persistence to
//               NSUserDefaults, and observable state for SwiftUI views.
//

import Foundation
import Combine

public enum ShowBehavior: String, CaseIterable, Codable {
    case click = "click"
    case hover = "hover"
    case scroll = "scroll"
    case clickOrHover = "clickOrHover"
}

public enum OverlayStyleMode: String, CaseIterable, Codable {
    case disabled = "disabled"
    case separatePills = "separatePills"
    case unifiedBar = "unifiedBar"
    case borderAndShadow = "borderAndShadow"
}

public final class AppConfiguration: ObservableObject {
    public static let shared = AppConfiguration()
    
    // MARK: - Published Properties
    @Published public var showBehavior: ShowBehavior = .clickOrHover
    @Published public var autoCollapseDelay: TimeInterval = 5.0
    @Published public var hoverActivationDelay: TimeInterval = 0.3
    @Published public var overlayStyle: OverlayStyleMode = .disabled
    @Published public var customItemSpacing: Int = 16
    @Published public var customItemPadding: Int = 8
    @Published public var enableTahoeXPCIsolation: Bool = true
    @Published public var enableVisualChangeTriggers: Bool = false
    @Published public var currentActiveProfileId: UUID = UUID()
    
    private let defaults = UserDefaults.standard
    private let domainPrefix = "com.lucasvulabs.furl."
    
    // MARK: - Initializer (Function 1/5)
    /// Initializes application configuration and loads saved preferences from UserDefaults.
    public init() {
        reloadFromDefaults()
    }
    
    // MARK: - Reload from Defaults (Function 2/5)
    /// Reads stored preferences from standard user defaults, applying sane defaults if keys are missing.
    public func reloadFromDefaults() {
        if let behaviorRaw = defaults.string(forKey: domainPrefix + "showBehavior"),
           let behavior = ShowBehavior(rawValue: behaviorRaw) {
            self.showBehavior = behavior
        } else {
            self.showBehavior = .clickOrHover
        }
        
        let storedDelay = defaults.double(forKey: domainPrefix + "autoCollapseDelay")
        self.autoCollapseDelay = storedDelay > 0 ? storedDelay : 5.0
        
        let storedHover = defaults.double(forKey: domainPrefix + "hoverActivationDelay")
        self.hoverActivationDelay = storedHover > 0 ? storedHover : 0.3
        
        if let styleRaw = defaults.string(forKey: domainPrefix + "overlayStyle"),
           let style = OverlayStyleMode(rawValue: styleRaw) {
            self.overlayStyle = style
        } else {
            self.overlayStyle = .disabled
        }
        
        let spacing = defaults.integer(forKey: domainPrefix + "customItemSpacing")
        self.customItemSpacing = spacing > 0 ? spacing : 16
        
        let padding = defaults.integer(forKey: domainPrefix + "customItemPadding")
        self.customItemPadding = padding > 0 ? padding : 8
        
        if defaults.object(forKey: domainPrefix + "enableTahoeXPCIsolation") != nil {
            self.enableTahoeXPCIsolation = defaults.bool(forKey: domainPrefix + "enableTahoeXPCIsolation")
        } else {
            self.enableTahoeXPCIsolation = true
        }
        
        self.enableVisualChangeTriggers = defaults.bool(forKey: domainPrefix + "enableVisualChangeTriggers")
        
        if let profileIdString = defaults.string(forKey: domainPrefix + "currentActiveProfileId"),
           let uuid = UUID(uuidString: profileIdString) {
            self.currentActiveProfileId = uuid
        }
    }
    
    // MARK: - Save to Defaults (Function 3/5)
    /// Serializes active in-memory settings to persistent UserDefaults.
    public func saveToDefaults() {
        defaults.set(showBehavior.rawValue, forKey: domainPrefix + "showBehavior")
        defaults.set(autoCollapseDelay, forKey: domainPrefix + "autoCollapseDelay")
        defaults.set(hoverActivationDelay, forKey: domainPrefix + "hoverActivationDelay")
        defaults.set(overlayStyle.rawValue, forKey: domainPrefix + "overlayStyle")
        defaults.set(customItemSpacing, forKey: domainPrefix + "customItemSpacing")
        defaults.set(customItemPadding, forKey: domainPrefix + "customItemPadding")
        defaults.set(enableTahoeXPCIsolation, forKey: domainPrefix + "enableTahoeXPCIsolation")
        defaults.set(enableVisualChangeTriggers, forKey: domainPrefix + "enableVisualChangeTriggers")
        defaults.set(currentActiveProfileId.uuidString, forKey: domainPrefix + "currentActiveProfileId")
        
        defaults.synchronize()
        LoggerService.shared.log(level: .debug, category: "AppConfiguration", message: "Saved preferences to UserDefaults.")
    }
    
    // MARK: - Reset to Factory Defaults (Function 4/5)
    /// Clears all keys in the Furl preferences domain and reverts properties to original defaults.
    public func resetToFactoryDefaults() {
        let dictionary = defaults.dictionaryRepresentation()
        for key in dictionary.keys where key.hasPrefix(domainPrefix) {
            defaults.removeObject(forKey: key)
        }
        defaults.synchronize()
        
        reloadFromDefaults()
        LoggerService.shared.log(level: .info, category: "AppConfiguration", message: "Reset configuration to factory defaults.")
    }
    
    // MARK: - Update Show Behavior (Function 5/5)
    /// Updates the trigger behavior mode (click, hover, scroll) and notifies dependent coordinators.
    public func updateShowBehavior(_ behavior: ShowBehavior) {
        guard self.showBehavior != behavior else { return }
        self.showBehavior = behavior
        saveToDefaults()
        
        // Notify StatusItemCoordinator on MainActor to reconfigure hover / click listeners
        let delay = self.autoCollapseDelay
        DispatchQueue.main.async {
            StatusItemCoordinator.shared.scheduleAutoCollapseTimer(timeout: delay)
        }
        LoggerService.shared.log(level: .info, category: "AppConfiguration", message: "Show behavior updated to: \(behavior.rawValue)")
    }
}
