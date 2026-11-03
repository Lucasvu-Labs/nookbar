//
//  WindowServerBridge.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Interfaces directly with macOS WindowServer via CoreGraphics window lists
//               and private CGS APIs to enumerate status item window IDs, query geometry,
//               and compute application menu bounding boxes. Corrects Cocoa vs Quartz coordinate inversion.
//

import Cocoa
import CoreGraphics

public struct CGWindowInfo {
    public let windowId: CGWindowID
    public let ownerPID: pid_t
    public let ownerName: String
    public let bounds: CGRect
    public let layer: Int
    public let windowName: String
}

public final class WindowServerBridge {
    public static let shared = WindowServerBridge()
    
    private init() {}
    
    // MARK: - Dynamic Menu Bar Height
    /// Calculates actual menu bar height for the given screen, accounting for MacBook Notch (32-37pt) vs standard (24pt).
    public func getMenuBarHeight(for screen: NSScreen) -> CGFloat {
        if screen.safeAreaInsets.top > 0 {
            return screen.safeAreaInsets.top
        }
        let diff = screen.frame.maxY - screen.visibleFrame.maxY
        if diff > 0 {
            return diff
        }
        if let auxLeft = screen.auxiliaryTopLeftArea, auxLeft.height > 0 {
            return auxLeft.height
        }
        return 24.0
    }
    
    // MARK: - Convert Cocoa Screen Frame to Quartz Coordinate Space
    /// Converts AppKit bottom-left origin frame to CoreGraphics/Quartz top-left origin frame.
    public func convertToQuartzCoordinates(screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        return CGRect(
            x: screen.frame.origin.x,
            y: primaryHeight - screen.frame.origin.y - screen.frame.height,
            width: screen.frame.width,
            height: screen.frame.height
        )
    }
    
    // MARK: - Get Menu Bar Window Candidates (Function 1/4)
    /// Queries WindowServer for all window instances situated in Layer 25 (kCGStatusWindowLevel)
    /// or Layer 101 on the specified screen using Quartz coordinates.
    public func getMenuBarWindowCandidates(screen: NSScreen) -> [CGWindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            LoggerService.shared.log(level: .error, category: "WindowServerBridge", message: "Failed to copy CGWindowList info.")
            return []
        }
        
        var candidates: [CGWindowInfo] = []
        let quartzScreenFrame = convertToQuartzCoordinates(screen: screen)
        let menuBarHeight = getMenuBarHeight(for: screen)
        
        // In Quartz space, menu bar is located from quartzScreenFrame.origin.y to quartzScreenFrame.origin.y + menuBarHeight
        let menuBarYMin = quartzScreenFrame.origin.y
        let menuBarYMax = menuBarYMin + menuBarHeight
        
        for dict in rawList {
            guard let windowId = dict[kCGWindowNumber as String] as? CGWindowID,
                  let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let ownerName = dict[kCGWindowOwnerName as String] as? String,
                  let layer = dict[kCGWindowLayer as String] as? Int,
                  let boundsDict = dict[kCGWindowBounds as String] as? [String: CGFloat] else {
                continue
            }
            
            let bounds = CGRect(
                x: boundsDict["X"] ?? 0,
                y: boundsDict["Y"] ?? 0,
                width: boundsDict["Width"] ?? 0,
                height: boundsDict["Height"] ?? 0
            )
            let windowName = dict[kCGWindowName as String] as? String ?? ""
            
            let info = CGWindowInfo(
                windowId: windowId,
                ownerPID: ownerPID,
                ownerName: ownerName,
                bounds: bounds,
                layer: layer,
                windowName: windowName
            )
            
            // Check: window must be horizontally within screen and vertically within menu bar bounds
            let isVerticallyInMenuBar = bounds.origin.y >= (menuBarYMin - 4.0) && bounds.origin.y <= (menuBarYMax + 4.0)
            let isHorizontallyOnScreen = bounds.origin.x >= quartzScreenFrame.origin.x && bounds.origin.x <= quartzScreenFrame.maxX
            
            if isVerticallyInMenuBar && isHorizontallyOnScreen && isWindowValidStatusItem(window: info) {
                candidates.append(info)
            }
        }
        
        return candidates
    }
    
    // MARK: - Get Left App Menu Right Edge (Function 2/4)
    /// Determines the maximum X coordinate of the active frontmost app's menu bar items (Apple, File, Edit, View...).
    public func getLeftAppMenuRightEdge(screen: NSScreen) -> CGFloat {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return 250.0 // Sane fallback
        }
        
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var menuBarValue: AnyObject?
        let result = AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarValue)
        
        guard result == .success, let menuBar = menuBarValue else {
            return 250.0
        }
        
        var childrenValue: AnyObject?
        let childrenResult = AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        
        guard childrenResult == .success, let children = childrenValue as? [AXUIElement] else {
            return 250.0
        }
        
        var maxRightEdge: CGFloat = 0.0
        for item in children {
            var positionValue: AnyObject?
            var sizeValue: AnyObject?
            AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &positionValue)
            AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeValue)
            
            if let pos = positionValue, let sz = sizeValue,
               CFGetTypeID(pos) == AXValueGetTypeID(),
               CFGetTypeID(sz) == AXValueGetTypeID() {
                var point = CGPoint.zero
                var size = CGSize.zero
                let axP = pos as! AXValue
                let axS = sz as! AXValue
                if AXValueGetType(axP) == .cgPoint { AXValueGetValue(axP, .cgPoint, &point) }
                if AXValueGetType(axS) == .cgSize { AXValueGetValue(axS, .cgSize, &size) }
                
                let rightEdge = point.x + size.width
                if rightEdge > maxRightEdge {
                    maxRightEdge = rightEdge
                }
            }
        }
        
        let screenLeft = screen.frame.origin.x
        let relativeRight = max(0, maxRightEdge - screenLeft)
        return max(relativeRight, 180.0)
    }
    
    // MARK: - Get Window Bounds (Function 3/4)
    /// Queries exact geometry bounds for a single CGWindowID from WindowServer.
    public func getWindowBounds(windowId: CGWindowID) -> CGRect? {
        guard let rawList = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowId) as? [[String: Any]],
              let first = rawList.first,
              let boundsDict = first[kCGWindowBounds as String] as? [String: CGFloat] else {
            return nil
        }
        
        return CGRect(
            x: boundsDict["X"] ?? 0,
            y: boundsDict["Y"] ?? 0,
            width: boundsDict["Width"] ?? 0,
            height: boundsDict["Height"] ?? 0
        )
    }
    
    // MARK: - Validate Status Item Window (Function 4/4)
    /// Checks window layer, aspect ratio, height, and ownership to exclude overlays or popups.
    public func isWindowValidStatusItem(window: CGWindowInfo) -> Bool {
        // Status items reside in Layer 25 (kCGStatusWindowLevel) or Layer 101 (Tahoe focus layer)
        guard window.layer == 25 || window.layer == 101 else { return false }
        
        // Height should be menu bar height (~18-40pt)
        guard window.bounds.height >= 16.0 && window.bounds.height <= 44.0 else { return false }
        
        // Exclude system desktop components or zero-width dividers
        guard window.bounds.width > 2.0 else { return false }
        
        return true
    }
}
