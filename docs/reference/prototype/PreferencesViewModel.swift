//
//  PreferencesViewModel.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: State management for the Settings window. Drives the visual drag-and-drop
//               canvas, handles zone migrations (Visible <-> Hidden <-> Always Hidden),
//               and persists customized arrangements to ProfileManager.
//

import SwiftUI
import Combine

@MainActor
public final class PreferencesViewModel: ObservableObject {
    @Published public var visibleItems: [MenuBarItemDescriptor] = []
    @Published public var hiddenItems: [MenuBarItemDescriptor] = []
    @Published public var alwaysHiddenItems: [MenuBarItemDescriptor] = []
    @Published public var searchText: String = ""
    @Published public var selectedProfile: Profile?
    
    public init() {
        loadItems()
    }
    
    // MARK: - Load Items (Function 1/5)
    /// Fetches all active items sorted by zone from LayoutEngine.
    public func loadItems() {
        self.visibleItems = LayoutEngine.shared.getItems(in: .visible)
        self.hiddenItems = LayoutEngine.shared.getItems(in: .hidden)
        self.alwaysHiddenItems = LayoutEngine.shared.getItems(in: .alwaysHidden)
        self.selectedProfile = ProfileManager.shared.activeProfile
    }
    
    // MARK: - Move Item Between Zones (Function 2/5)
    /// Moves an item from one zone to another at a specified index in response to a drag-and-drop gesture.
    public func moveItem(itemId: String, fromZone: MenuBarZone, toZone: MenuBarZone, destinationIndex: Int) {
        // System protected items cannot be moved out of visible zone
        let allCurrent = visibleItems + hiddenItems + alwaysHiddenItems
        if let existing = allCurrent.first(where: { $0.id == itemId }), existing.isSystemProtected {
            LoggerService.shared.log(level: .warning, category: "Preferences", message: "Cannot move system protected item: \(itemId)")
            return
        }
        
        // Find item in source zone
        var itemToMove: MenuBarItemDescriptor?
        
        switch fromZone {
        case .visible:
            if let idx = visibleItems.firstIndex(where: { $0.id == itemId }) {
                itemToMove = visibleItems.remove(at: idx)
            }
        case .hidden:
            if let idx = hiddenItems.firstIndex(where: { $0.id == itemId }) {
                itemToMove = hiddenItems.remove(at: idx)
            }
        case .alwaysHidden:
            if let idx = alwaysHiddenItems.firstIndex(where: { $0.id == itemId }) {
                itemToMove = alwaysHiddenItems.remove(at: idx)
            }
        }
        
        guard var item = itemToMove else { return }
        item.currentZone = toZone
        item.configuredZone = toZone
        
        // Insert into destination zone
        switch toZone {
        case .visible:
            let safeIdx = min(max(destinationIndex, 0), visibleItems.count)
            visibleItems.insert(item, at: safeIdx)
        case .hidden:
            let safeIdx = min(max(destinationIndex, 0), hiddenItems.count)
            hiddenItems.insert(item, at: safeIdx)
        case .alwaysHidden:
            let safeIdx = min(max(destinationIndex, 0), alwaysHiddenItems.count)
            alwaysHiddenItems.insert(item, at: safeIdx)
        }
        
        // Notify LayoutEngine
        LayoutEngine.shared.reorderItem(itemId: itemId, toIndex: destinationIndex, in: toZone)
        saveArrangement()
    }
    
    // MARK: - Save Arrangement (Function 3/5)
    /// Serializes active arrangement into the currently selected Profile.
    public func saveArrangement() {
        guard var profile = selectedProfile else { return }
        
        var assignments: [ItemZoneAssignment] = []
        
        for (idx, item) in visibleItems.enumerated() {
            assignments.append(ItemZoneAssignment(itemId: item.id, zone: .visible, orderIndex: idx))
        }
        for (idx, item) in hiddenItems.enumerated() {
            assignments.append(ItemZoneAssignment(itemId: item.id, zone: .hidden, orderIndex: idx))
        }
        for (idx, item) in alwaysHiddenItems.enumerated() {
            assignments.append(ItemZoneAssignment(itemId: item.id, zone: .alwaysHidden, orderIndex: idx))
        }
        
        profile.assignments = assignments
        self.selectedProfile = profile
        
        // Update in ProfileManager
        if ProfileManager.shared.profiles.contains(where: { $0.id == profile.id }) {
            ProfileManager.shared.applyProfileLayout(profile: profile)
        }
        
        PersistenceManager.shared.saveContext()
        LoggerService.shared.log(level: .info, category: "Preferences", message: "Saved updated menu bar arrangement to profile.")
    }
    
    // MARK: - Filter Items (Function 4/5)
    /// Filters items across zones matching search query.
    public func filterItems(in zone: MenuBarZone) -> [MenuBarItemDescriptor] {
        let items: [MenuBarItemDescriptor]
        switch zone {
        case .visible: items = visibleItems
        case .hidden: items = hiddenItems
        case .alwaysHidden: items = alwaysHiddenItems
        }
        
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else {
            return items
        }
        
        return items.filter {
            $0.itemTitle.localizedCaseInsensitiveContains(searchText) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    // MARK: - Reset To Defaults (Function 5/5)
    /// Re-scans system items and reloads default distribution.
    public func resetToDefaults() {
        if let screen = NSScreen.main {
            _ = LayoutEngine.shared.performInitialScan(screen: screen)
            loadItems()
        }
    }
}
