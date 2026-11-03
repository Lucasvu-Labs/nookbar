//
//  AccessibilityIndexer.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Scans running application AX hierarchies, correlates AXUIElements with WindowServer
//               CGWindows using geometric Intersection-over-Union (IoU >= 0.65), and extracts descriptors.
//

import Cocoa
import ApplicationServices

public final class AccessibilityIndexer {
    public static let shared = AccessibilityIndexer()
    
    private var axElementCache: [String: AXUIElement] = [:]
    private let queue = DispatchQueue(label: "com.lucasvulabs.furl.axindexer")
    
    // System bundle identifiers that must remain protected in visible zone
    private let systemProtectedBundleIds: Set<String> = [
        "com.apple.controlcenter",
        "com.apple.Spotlight",
        "com.apple.Siri",
        "com.apple.menuextra.clock"
    ]
    
    private init() {}
    
    // MARK: - Index All Items (Function 1/6)
    /// Combines WindowServer window list and Accessibility elements to produce an accurate item registry.
    public func indexAllItems(screen: NSScreen) -> [MenuBarItemDescriptor] {
        let windowCandidates = WindowServerBridge.shared.getMenuBarWindowCandidates(screen: screen)
        var descriptors: [MenuBarItemDescriptor] = []
        
        for window in windowCandidates {
            let axItems = queryAppAXItems(pid: window.ownerPID)
            if let bestAX = findBestMatchingDescriptor(window: window, axItems: axItems) {
                if let descriptor = extractDescriptor(element: bestAX, window: window) {
                    descriptors.append(descriptor)
                }
            } else {
                // If AX matching is unavailable, fallback to WindowServer metadata
                let bundleId = NSRunningApplication(processIdentifier: window.ownerPID)?.bundleIdentifier ?? window.ownerName
                let title = DisplayNameResolver.shared.resolve(bundleId: bundleId, axTitle: window.windowName.isEmpty ? nil : window.windowName)
                let item = MenuBarItemDescriptor(
                    bundleIdentifier: bundleId,
                    itemTitle: title,
                    windowId: window.windowId,
                    frame: window.bounds,
                    isSystemProtected: isSystemProtected(bundleId: bundleId)
                )
                descriptors.append(item)
            }
        }
        
        return descriptors
    }
    
    // MARK: - Query App AX Items (Function 2/6)
    /// Resolves AXMenuBar items for a given application PID using AXMenuBarElementResolver.
    public func queryAppAXItems(pid: pid_t) -> [AXUIElement] {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        let menuBars = AXMenuBarElementResolver.shared.menuBars(appElement: appElement)
        
        guard let statusMenuBar = AXMenuBarElementResolver.shared.selectTargetMenuBar(menuBars: menuBars) else {
            return []
        }
        
        let rawItems = AXMenuBarElementResolver.shared.menuBarItems(menuBar: statusMenuBar)
        var unwrapped: [AXUIElement] = []
        for item in rawItems {
            unwrapped.append(contentsOf: AXMenuBarElementResolver.shared.unwrapGroupElement(element: item))
        }
        return unwrapped
    }
    
    // MARK: - Extract Descriptor (Function 3/6)
    /// Reads title, frame, role, and bundle ID from matched AXUIElement and CGWindow.
    public func extractDescriptor(element: AXUIElement, window: CGWindowInfo) -> MenuBarItemDescriptor? {
        var titleValue: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue)
        let rawTitle = titleValue as? String
        
        let bundleId = NSRunningApplication(processIdentifier: window.ownerPID)?.bundleIdentifier ?? window.ownerName
        let resolvedTitle = DisplayNameResolver.shared.resolve(bundleId: bundleId, axTitle: rawTitle)
        
        return MenuBarItemDescriptor(
            bundleIdentifier: bundleId,
            itemTitle: resolvedTitle,
            windowId: window.windowId,
            frame: window.bounds,
            isSystemProtected: isSystemProtected(bundleId: bundleId)
        )
    }
    
    // MARK: - Find Best Matching Descriptor (IoU >= 0.65) (Function 4/6)
    /// Correlates AX element bounding frame with WindowServer window bounds using IoU.
    public func findBestMatchingDescriptor(window: CGWindowInfo, axItems: [AXUIElement]) -> AXUIElement? {
        var bestMatch: AXUIElement?
        var highestIoU: CGFloat = 0.0
        
        for item in axItems {
            var posValue: AnyObject?
            var sizeValue: AnyObject?
            AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posValue)
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeValue)
            
            guard let pos = posValue, let sz = sizeValue,
                  CFGetTypeID(pos) == AXValueGetTypeID(),
                  CFGetTypeID(sz) == AXValueGetTypeID() else { continue }
            var point = CGPoint.zero
            var size = CGSize.zero
            let axPos = pos as! AXValue
            let axSz = sz as! AXValue
            guard AXValueGetType(axPos) == .cgPoint, AXValueGetValue(axPos, .cgPoint, &point),
                  AXValueGetType(axSz) == .cgSize, AXValueGetValue(axSz, .cgSize, &size) else { continue }
            
            let axRect = CGRect(origin: point, size: size)
            
            // Calculate Intersection-over-Union (IoU)
            let intersection = window.bounds.intersection(axRect)
            if !intersection.isNull {
                let intersectionArea = intersection.width * intersection.height
                let unionArea = (window.bounds.width * window.bounds.height) + (axRect.width * axRect.height) - intersectionArea
                let iou = unionArea > 0 ? (intersectionArea / unionArea) : 0.0
                
                if iou >= 0.65 && iou > highestIoU {
                    highestIoU = iou
                    bestMatch = item
                }
            }
        }
        
        return bestMatch
    }
    
    // MARK: - System Protection Check (Function 5/6)
    /// Returns true if item belongs to Apple system services that must not be hidden.
    public func isSystemProtected(bundleId: String) -> Bool {
        return systemProtectedBundleIds.contains(bundleId)
    }
    
    // MARK: - Invalidate Cache (Function 6/6)
    /// Clears cached AX element references.
    public func invalidateCache() {
        queue.async {
            self.axElementCache.removeAll()
        }
    }
}
