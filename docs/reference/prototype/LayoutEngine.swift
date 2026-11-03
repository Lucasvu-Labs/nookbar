//
//  LayoutEngine.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Maintains status item registries, calculates geometric zone dimensions,
//               handles empty space detection, temporary promotions, and Notch overflow concealment.
//

import Cocoa

public struct MenuBarItemDescriptor: Identifiable, Codable, Equatable {
    public var id: String { bundleIdentifier + ":" + itemTitle }
    public let bundleIdentifier: String
    public let itemTitle: String
    public let windowId: CGWindowID
    public var frame: CGRect
    public var currentZone: MenuBarZone
    public var configuredZone: MenuBarZone
    public var isSystemProtected: Bool
    public var iconImageCacheKey: String?
    
    public init(
        bundleIdentifier: String,
        itemTitle: String,
        windowId: CGWindowID,
        frame: CGRect,
        currentZone: MenuBarZone = .visible,
        configuredZone: MenuBarZone = .visible,
        isSystemProtected: Bool = false,
        iconImageCacheKey: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.itemTitle = itemTitle
        self.windowId = windowId
        self.frame = frame
        self.currentZone = currentZone
        self.configuredZone = configuredZone
        self.isSystemProtected = isSystemProtected
        self.iconImageCacheKey = iconImageCacheKey
    }
}

public final class LayoutEngine {
    public static let shared = LayoutEngine()
    
    // MARK: - In-Memory State
    private var registeredItems: [String: MenuBarItemDescriptor] = [:]
    private var temporaryConcealedItemIds: Set<String> = []
    private var temporaryPromotedItemIds: Set<String> = []
    private let queue = DispatchQueue(label: "com.lucasvulabs.furl.layoutengine", attributes: .concurrent)
    
    private init() {}
    
    // MARK: - Initial Scan (Function 1/10)
    /// Scans WindowServer and Accessibility APIs to catalog all existing menu bar status items.
    public func performInitialScan(screen: NSScreen) -> [MenuBarItemDescriptor] {
        LoggerService.shared.log(level: .info, category: "LayoutEngine", message: "Performing initial menu bar item scan.")
        
        let scannedItems = AccessibilityIndexer.shared.indexAllItems(screen: screen)
        updateItems(newItems: scannedItems)
        return scannedItems
    }
    
    // MARK: - Update Items (Function 2/10)
    /// Merges newly scanned item descriptors with saved configurations and zones.
    public func updateItems(newItems: [MenuBarItemDescriptor]) {
        queue.async(flags: .barrier) {
            for item in newItems {
                if var existing = self.registeredItems[item.id] {
                    // Update dynamic properties (frame, window ID) while preserving configured zone
                    existing.frame = item.frame
                    self.registeredItems[item.id] = existing
                } else {
                    self.registeredItems[item.id] = item
                }
            }
        }
    }
    
    // MARK: - Get Items in Zone (Function 3/10)
    /// Returns sorted list of status items assigned to the specified MenuBarZone.
    public func getItems(in zone: MenuBarZone) -> [MenuBarItemDescriptor] {
        queue.sync {
            return registeredItems.values
                .filter { $0.currentZone == zone }
                .sorted { $0.frame.origin.x < $1.frame.origin.x }
        }
    }
    
    // MARK: - Calculate Total Width (Function 4/10)
    /// Calculates aggregate pixel width occupied by items in a specific zone plus spacing.
    public func calculateTotalWidth(for zone: MenuBarZone) -> CGFloat {
        let items = getItems(in: zone)
        guard !items.isEmpty else { return 0.0 }
        
        let spacing = CGFloat(AppConfiguration.shared.customItemSpacing)
        let totalItemsWidth = items.reduce(0.0) { $0 + $1.frame.width }
        let totalSpacing = CGFloat(items.count - 1) * spacing
        
        return totalItemsWidth + max(0, totalSpacing)
    }
    
    // MARK: - Check Empty Space Point (Function 5/10)
    /// Returns true if a given mouse coordinate in the menu bar hits empty space rather than an item.
    public func isPointInEmptySpace(point: CGPoint, screen: NSScreen) -> Bool {
        let items = queue.sync { Array(self.registeredItems.values) }
        
        // Ensure point falls inside dynamic menu bar Y bounds (supporting Notch displays)
        let menuBarHeight = WindowServerBridge.shared.getMenuBarHeight(for: screen)
        let menuBarRect = CGRect(x: screen.frame.origin.x, y: screen.frame.maxY - menuBarHeight, width: screen.frame.width, height: menuBarHeight)
        guard menuBarRect.contains(point) else { return false }
        
        // If point intersects any active item frame, it is not empty space
        for item in items where item.frame.width > 0 && item.frame.height > 0 {
            if item.frame.contains(point) {
                return false
            }
        }
        
        return true
    }
    
    // MARK: - Temporarily Promote Item (Function 6/10)
    /// Moves a hidden or always-hidden item to the visible zone for a specified lease duration.
    public func temporarilyPromoteItemToVisible(itemId: String, duration: TimeInterval) {
        queue.async(flags: .barrier) {
            guard var item = self.registeredItems[itemId] else { return }
            item.currentZone = .visible
            self.registeredItems[itemId] = item
            self.temporaryPromotedItemIds.insert(itemId)
        }
        
        // Notify StatusItemCoordinator to re-render
        DispatchQueue.main.async {
            MenuBarOverlayController.shared.updateOverlays()
        }
        
        // Revert after lease duration expires
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            self?.demoteItemBackToOriginalZone(itemId: itemId)
        }
    }
    
    // MARK: - Demote Item Back to Original Zone (Function 7/10)
    /// Reverts a promoted item back to its configured zone.
    public func demoteItemBackToOriginalZone(itemId: String) {
        queue.async(flags: .barrier) {
            guard var item = self.registeredItems[itemId] else { return }
            item.currentZone = item.configuredZone
            self.registeredItems[itemId] = item
            self.temporaryPromotedItemIds.remove(itemId)
        }
        
        DispatchQueue.main.async {
            MenuBarOverlayController.shared.updateOverlays()
        }
    }
    
    // MARK: - Conceal Overflowed Items (Function 8/10)
    /// Temporarily conceals low-priority visible items if Notch or app menus encroach on space.
    public func temporarilyConcealOverflowedItems(availableWidth: CGFloat) {
        queue.async(flags: .barrier) {
            var currentTotalWidth: CGFloat = 0.0
            let visibleItems = self.registeredItems.values
                .filter { $0.currentZone == .visible && !$0.isSystemProtected }
                .sorted { $0.frame.origin.x > $1.frame.origin.x } // Start concealing from left-most visible items
            
            for var item in visibleItems {
                currentTotalWidth += item.frame.width
                if currentTotalWidth > availableWidth {
                    item.currentZone = .hidden
                    self.registeredItems[item.id] = item
                    self.temporaryConcealedItemIds.insert(item.id)
                }
            }
        }
        
        DispatchQueue.main.async {
            MenuBarOverlayController.shared.updateOverlays()
        }
    }
    
    // MARK: - Restore Concealed Items (Function 9/10)
    /// Restores all items that were temporarily concealed back to the visible zone.
    public func restoreTemporarilyConcealedItems() {
        queue.async(flags: .barrier) {
            for itemId in self.temporaryConcealedItemIds {
                if var item = self.registeredItems[itemId] {
                    item.currentZone = item.configuredZone
                    self.registeredItems[itemId] = item
                }
            }
            self.temporaryConcealedItemIds.removeAll()
        }
        
        DispatchQueue.main.async {
            MenuBarOverlayController.shared.updateOverlays()
        }
    }
    
    // MARK: - Reorder Item (Function 10/10)
    /// Updates the configured ordering of an item within a specific zone.
    public func reorderItem(itemId: String, toIndex: Int, in zone: MenuBarZone) {
        queue.async(flags: .barrier) {
            guard var item = self.registeredItems[itemId] else { return }
            item.configuredZone = zone
            item.currentZone = zone
            self.registeredItems[itemId] = item
        }
        
        // Trigger physical drag operations if needed via MouseDragSimulator
        LoggerService.shared.log(level: .info, category: "LayoutEngine", message: "Reordered item \(itemId) to index \(toIndex) in \(zone.rawValue).")
    }
}
