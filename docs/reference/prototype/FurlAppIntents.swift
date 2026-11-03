//
//  FurlAppIntents.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Automation Layer
//  Description: AppIntents implementation for modern macOS 14+ Shortcuts.app, Spotlight,
//               and Siri voice commands, fulfilling requirement AUTO-02.
//

import AppIntents
import Cocoa

// MARK: - Toggle Hidden Zone Intent
@available(macOS 14.0, *)
public struct ToggleHiddenZoneIntent: AppIntent {
    public static var title: LocalizedStringResource = "Toggle Hidden Menu Bar"
    public static var description = IntentDescription("Expands or collapses the hidden menu bar items in Furl.")
    public static var openAppWhenRun: Bool = false
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        StatusItemCoordinator.shared.toggleHiddenZone()
        let isExpanded = StatusItemCoordinator.shared.isHiddenZoneExpanded
        let statusText = isExpanded ? "Hidden menu items revealed" : "Hidden menu items collapsed"
        return .result(dialog: IntentDialog(stringLiteral: statusText))
    }
}

// MARK: - Show All Items Intent
@available(macOS 14.0, *)
public struct ShowAllItemsIntent: AppIntent {
    public static var title: LocalizedStringResource = "Show All Menu Bar Items"
    public static var description = IntentDescription("Temporarily reveals both hidden and always-hidden menu bar zones.")
    public static var openAppWhenRun: Bool = false
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        StatusItemCoordinator.shared.showAllAction()
        return .result(dialog: "All menu bar items are now visible")
    }
}

// MARK: - Switch Profile Intent
@available(macOS 14.0, *)
public struct SwitchProfileIntent: AppIntent {
    public static var title: LocalizedStringResource = "Switch Furl Profile"
    public static var description = IntentDescription("Activates a specific Furl menu bar layout profile.")
    public static var openAppWhenRun: Bool = false
    
    @Parameter(title: "Profile Name")
    public var profileName: String
    
    public init() {}
    public init(profileName: String) {
        self.profileName = profileName
    }
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let profiles = ProfileManager.shared.profiles
        guard let match = profiles.first(where: { $0.name.caseInsensitiveCompare(profileName) == .orderedSame }) else {
            throw NSError(domain: "FurlAppIntents", code: 404, userInfo: [NSLocalizedDescriptionKey: "Profile '\(profileName)' not found."])
        }
        
        ProfileManager.shared.switchToProfile(id: match.id)
        return .result(dialog: "Switched to '\(match.name)' profile")
    }
}

// MARK: - App Shortcuts Provider for Siri & Shortcuts.app
@available(macOS 14.0, *)
public struct FurlShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleHiddenZoneIntent(),
            phrases: [
                "Toggle menu bar in \(.applicationName)",
                "Show hidden items in \(.applicationName)",
                "Hide menu bar items with \(.applicationName)"
            ],
            shortTitle: "Toggle Hidden Zone",
            systemImageName: "menubar.arrow.down.rectangle"
        )
        
        AppShortcut(
            intent: ShowAllItemsIntent(),
            phrases: [
                "Show all items in \(.applicationName)",
                "Reveal full menu bar with \(.applicationName)"
            ],
            shortTitle: "Show All Items",
            systemImageName: "eye.fill"
        )
    }
}
