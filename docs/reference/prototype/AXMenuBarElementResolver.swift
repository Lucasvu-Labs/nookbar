//
//  AXMenuBarElementResolver.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Resolves AXUIElement hierarchy for menu bars, distinguishing between
//               menuBars[0] (app menu: File/Edit/View) and menuBars[1] (status item bar),
//               and unwraps nested group hierarchies up to depth 4.
//

import Cocoa
import ApplicationServices

public final class AXMenuBarElementResolver {
    public static let shared = AXMenuBarElementResolver()
    
    private init() {}
    
    // MARK: - Menu Bars Query (Function 1/5)
    /// Queries the application's root AXUIElement for children having the AXMenuBar role.
    public func menuBars(appElement: AXUIElement) -> [AXUIElement] {
        var childrenValue: AnyObject?
        let result = AXUIElementCopyAttributeValue(appElement, kAXChildrenAttribute as CFString, &childrenValue)
        
        guard result == .success, let children = childrenValue as? [AXUIElement] else {
            return []
        }
        
        var matchingBars: [AXUIElement] = []
        for child in children {
            var roleValue: AnyObject?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleValue)
            if let role = roleValue as? String, role == (kAXMenuBarRole as String) {
                matchingBars.append(child)
            }
        }
        
        return matchingBars
    }
    
    // MARK: - Select Target Menu Bar (Function 2/5)
    /// In macOS, menuBars[0] is typically the standard application menu (Apple, File, Edit),
    /// while menuBars[1] is the status item bar (Control Center, extra items).
    public func selectTargetMenuBar(menuBars: [AXUIElement]) -> AXUIElement? {
        if menuBars.count > 1 {
            // Index 1 contains status items
            return menuBars[1]
        } else if let first = menuBars.first {
            // Single menu bar app
            return first
        }
        return nil
    }
    
    // MARK: - Menu Bar Items (Function 3/5)
    /// Extracts all children from the target status menu bar AXUIElement.
    public func menuBarItems(menuBar: AXUIElement) -> [AXUIElement] {
        var childrenValue: AnyObject?
        let result = AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenValue)
        
        guard result == .success, let children = childrenValue as? [AXUIElement] else {
            return []
        }
        return children
    }
    
    // MARK: - Status Menu Role Check (Function 4/5)
    /// Checks whether an AXUIElement possesses a status item role (AXMenuButton, AXMenuBarItem, AXStatusItem).
    public func isStatusMenuRole(element: AXUIElement) -> Bool {
        var roleValue: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
        guard let role = roleValue as? String else { return false }
        
        return role == (kAXMenuBarItemRole as String) ||
               role == (kAXMenuButtonRole as String) ||
               role == "AXStatusItem"
    }
    
    // MARK: - Unwrap Group Element (Depth <= 4) (Function 5/5)
    /// Recursively unwraps nested AXGroup containers to reveal underlying status menu items.
    public func unwrapGroupElement(element: AXUIElement) -> [AXUIElement] {
        var results: [AXUIElement] = []
        
        func recurse(current: AXUIElement, currentDepth: Int) {
            guard currentDepth <= 4 else { return }
            
            if isStatusMenuRole(element: current) {
                results.append(current)
                return
            }
            
            var roleValue: AnyObject?
            AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &roleValue)
            let role = roleValue as? String ?? ""
            
            if role == (kAXGroupRole as String) || role == (kAXMenuBarRole as String) {
                var childrenValue: AnyObject?
                if AXUIElementCopyAttributeValue(current, kAXChildrenAttribute as CFString, &childrenValue) == .success,
                   let children = childrenValue as? [AXUIElement] {
                    for child in children {
                        recurse(current: child, currentDepth: currentDepth + 1)
                    }
                }
            }
        }
        
        recurse(current: element, currentDepth: 1)
        return results
    }
}
