//
//  SpacersAndGroupsManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Manages user-created empty spacer NSStatusItems and logical item groups
//               (collapsing multiple utility icons behind a single group header icon).
//

import Cocoa

public struct CustomSpacer: Identifiable, Codable {
    public let id: UUID
    public var width: CGFloat
    public var zone: MenuBarZone
}

public struct ItemGroup: Identifiable, Codable {
    public let id: UUID
    public var name: String
    public var iconSymbol: String
    public var itemIds: [String]
    public var isExpanded: Bool
    public var badgeCount: Int
}

@MainActor
public final class SpacersAndGroupsManager {
    public static let shared = SpacersAndGroupsManager()
    
    public private(set) var spacers: [CustomSpacer] = []
    public private(set) var groups: [ItemGroup] = []
    
    // In-memory mapping of spacer ID to real NSStatusItem
    private var spacerStatusItems: [UUID: NSStatusItem] = [:]
    private var groupStatusItems: [UUID: NSStatusItem] = [:]
    
    private init() {}
    
    // MARK: - Create Custom Spacer (Function 1/8)
    /// Instantiates a new empty NSStatusItem with a transparent view of the specified pixel width.
    public func createCustomSpacer(width: CGFloat, zone: MenuBarZone) -> CustomSpacer {
        let spacer = CustomSpacer(id: UUID(), width: width, zone: zone)
        spacers.append(spacer)
        
        let item = NSStatusBar.system.statusItem(withLength: width)
        item.autosaveName = "com.lucasvulabs.furl.spacer.\(spacer.id.uuidString)"
        if let button = item.button {
            button.isTransparent = true
            button.isEnabled = false
        }
        
        spacerStatusItems[spacer.id] = item
        PersistenceManager.shared.saveSpacers(spacers)
        LoggerService.shared.log(level: .info, category: "Spacers", message: "Created spacer of width \(width)pt.")
        return spacer
    }
    
    // MARK: - Remove Custom Spacer (Function 2/8)
    /// Removes the spacer from the status bar and frees its NSStatusItem.
    public func removeCustomSpacer(id: UUID) {
        guard let index = spacers.firstIndex(where: { $0.id == id }) else { return }
        spacers.remove(at: index)
        
        if let item = spacerStatusItems.removeValue(forKey: id) {
            NSStatusBar.system.removeStatusItem(item)
        }
        
        PersistenceManager.shared.saveSpacers(spacers)
        LoggerService.shared.log(level: .info, category: "Spacers", message: "Removed spacer: \(id)")
    }
    
    // MARK: - Update Spacer Width (Function 3/8)
    /// Resizes the physical pixel length of an existing spacer status item.
    public func updateSpacerWidth(id: UUID, newWidth: CGFloat) {
        guard let index = spacers.firstIndex(where: { $0.id == id }) else { return }
        spacers[index].width = newWidth
        
        if let item = spacerStatusItems[id] {
            item.length = newWidth
        }
        
        PersistenceManager.shared.saveSpacers(spacers)
    }
    
    // MARK: - Create Item Group (Function 4/8)
    /// Creates a logical group that collapses multiple status items behind a single header icon.
    public func createItemGroup(name: String, icon: String, itemIds: [String]) -> ItemGroup {
        let group = ItemGroup(id: UUID(), name: name, iconSymbol: icon, itemIds: itemIds, isExpanded: false, badgeCount: itemIds.count)
        groups.append(group)
        
        // Setup header status item
        let headerItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        headerItem.autosaveName = "com.lucasvulabs.furl.group.\(group.id.uuidString)"
        if let button = headerItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: name)?.withSymbolConfiguration(config)
            button.target = self
            button.action = #selector(handleGroupHeaderClick(_:))
        }
        
        groupStatusItems[group.id] = headerItem
        PersistenceManager.shared.saveGroups(groups)
        LoggerService.shared.log(level: .info, category: "Groups", message: "Created group '\(name)' with \(itemIds.count) items.")
        return group
    }
    
    @objc private func handleGroupHeaderClick(_ sender: NSStatusBarButton) {
        // Find which group header was clicked
        for (id, item) in groupStatusItems where item.button == sender {
            toggleGroupExpansion(groupId: id)
            break
        }
    }
    
    // MARK: - Toggle Group Expansion (Function 5/8)
    /// Toggles the group items between collapsed (hidden) and expanded states.
    public func toggleGroupExpansion(groupId: UUID) {
        guard let index = groups.firstIndex(where: { $0.id == groupId }) else { return }
        groups[index].isExpanded.toggle()
        let isExpanded = groups[index].isExpanded
        
        for itemId in groups[index].itemIds {
            if isExpanded {
                LayoutEngine.shared.temporarilyPromoteItemToVisible(itemId: itemId, duration: 15.0)
            } else {
                LayoutEngine.shared.demoteItemBackToOriginalZone(itemId: itemId)
            }
        }
        
        LoggerService.shared.log(level: .info, category: "Groups", message: "Toggled group '\(groups[index].name)' expansion to: \(isExpanded)")
    }
    
    // MARK: - Add Item to Group (Function 6/8)
    /// Associates a menu bar item ID with an existing group.
    public func addItemToGroup(groupId: UUID, itemId: String) {
        guard let index = groups.firstIndex(where: { $0.id == groupId }) else { return }
        if !groups[index].itemIds.contains(itemId) {
            groups[index].itemIds.append(itemId)
            updateGroupBadge(groupId: groupId, count: groups[index].itemIds.count)
            PersistenceManager.shared.saveGroups(groups)
        }
    }
    
    // MARK: - Remove Item from Group (Function 7/8)
    /// Disassociates an item ID from a group.
    public func removeItemFromGroup(groupId: UUID, itemId: String) {
        guard let index = groups.firstIndex(where: { $0.id == groupId }) else { return }
        groups[index].itemIds.removeAll { $0 == itemId }
        updateGroupBadge(groupId: groupId, count: groups[index].itemIds.count)
        PersistenceManager.shared.saveGroups(groups)
    }
    
    // MARK: - Update Group Badge (Function 8/8)
    /// Renders an item count badge or indicator on the group's header button.
    public func updateGroupBadge(groupId: UUID, count: Int) {
        guard let item = groupStatusItems[groupId], let button = item.button else { return }
        button.toolTip = "\(count) items in group"
    }
}
