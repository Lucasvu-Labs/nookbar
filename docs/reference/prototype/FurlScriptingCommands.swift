//
//  FurlScriptingCommands.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Automation Layer
//  Description: NSScriptCommand subclasses implementing Furl's AppleScript / JXA dictionary
//               commands (defined in Furl.sdef) for external scripting and macOS Shortcuts automation.
//

import Cocoa

// MARK: - Toggle Hidden Zone Script Command (Function 1/5)
public final class ToggleHiddenZoneCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            StatusItemCoordinator.shared.toggleHiddenZone()
        }
        return true
    }
}

// MARK: - Open Quick Search Script Command (Function 2/5)
public final class OpenQuickSearchCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        DispatchQueue.main.async {
            QuickSearchPalette.shared.present()
        }
        return true
    }
}

// MARK: - List Items Script Command (Function 3/5)
public final class ListItemsCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        let allItems = LayoutEngine.shared.getItems(in: .visible) +
                       LayoutEngine.shared.getItems(in: .hidden) +
                       LayoutEngine.shared.getItems(in: .alwaysHidden)
        
        let itemDictionaries = allItems.map { item -> [String: Any] in
            return [
                "id": item.id,
                "title": item.itemTitle,
                "bundleIdentifier": item.bundleIdentifier,
                "zone": item.currentZone.rawValue,
                "isProtected": item.isSystemProtected
            ]
        }
        return itemDictionaries
    }
}

// MARK: - Click Item Script Command (Function 4/5)
public final class ClickItemCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        guard let arguments = self.evaluatedArguments,
              let rawTargetId = arguments["targetId"] as? String else {
            self.scriptErrorNumber = NSRequiredArgumentsMissingScriptError
            self.scriptErrorString = "Missing required argument 'targetId'."
            return false
        }
        
        let targetId = rawTargetId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetId.isEmpty, targetId.count <= 128 else {
            self.scriptErrorNumber = NSReceiversCantHandleCommandScriptError
            self.scriptErrorString = "Invalid targetId argument: must be non-empty and under 128 characters."
            return false
        }
        
        let allItems = LayoutEngine.shared.getItems(in: .visible) +
                       LayoutEngine.shared.getItems(in: .hidden) +
                       LayoutEngine.shared.getItems(in: .alwaysHidden)
        
        guard let item = allItems.first(where: {
            $0.id.caseInsensitiveCompare(targetId) == .orderedSame ||
            $0.itemTitle.caseInsensitiveCompare(targetId) == .orderedSame
        }) else {
            self.scriptErrorNumber = NSReceiversCantHandleCommandScriptError
            self.scriptErrorString = "Menu bar item with ID or Title '\(targetId)' not found."
            return false
        }
        
        Task { @MainActor in
            ClickDelegator.shared.delegateClick(item: item)
        }
        return true
    }
}

// MARK: - Switch Profile Script Command (Function 5/5)
public final class SwitchProfileCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        guard let arguments = self.evaluatedArguments,
              let profileName = arguments["name"] as? String else {
            self.scriptErrorNumber = NSRequiredArgumentsMissingScriptError
            self.scriptErrorString = "Missing required argument 'name'."
            return false
        }
        
        let profiles = ProfileManager.shared.profiles
        guard let match = profiles.first(where: { $0.name.caseInsensitiveCompare(profileName) == .orderedSame }) else {
            self.scriptErrorNumber = NSReceiversCantHandleCommandScriptError
            self.scriptErrorString = "Profile named '\(profileName)' not found."
            return false
        }
        
        DispatchQueue.main.async {
            ProfileManager.shared.switchToProfile(id: match.id)
        }
        return true
    }
}
