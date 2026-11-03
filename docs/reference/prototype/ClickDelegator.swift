//
//  ClickDelegator.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Enables clicking on offscreen/hidden menu bar items by temporarily expanding
//               the divider, determining on-screen target coordinates, dispatching synthesized clicks,
//               and re-collapsing automatically with an 8-second watchdog timer and observer cleanup.
//

import Cocoa
import CoreGraphics
import ApplicationServices

@MainActor
public final class ClickDelegator {
    public static let shared = ClickDelegator()
    
    private var activeMenuObserver: AXObserver?
    private var observedElement: AXUIElement?
    private var watchdogTimer: DispatchWorkItem?
    
    private init() {}
    
    // MARK: - Delegate Click (Function 1/4)
    /// Master orchestration for clicking an item from Quick Search, Secondary Bar, or automation.
    /// Ensures visibility, posts synthetic mouse click, and registers AX observer with an 8s watchdog.
    public func delegateClick(item: MenuBarItemDescriptor) {
        LoggerService.shared.log(level: .info, category: "ClickDelegator", message: "Delegating click to item: \(item.id)")
        
        Task { @MainActor in
            // Step 1: Ensure item is positioned on-screen and get click coordinate
            guard let clickPoint = await self.ensureItemVisibleOnScreen(item: item) else {
                LoggerService.shared.log(level: .error, category: "ClickDelegator", message: "Failed to position item on-screen for click.")
                return
            }
            
            // Step 2: Synthesize click events at resolved coordinate
            self.synthesizeClickEvents(at: clickPoint)
            
            // Step 3: Observe menu close to automatically re-collapse if item was in hidden or always-hidden zone
            if item.configuredZone != .visible {
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleIdentifier)
                if let targetApp = runningApps.first {
                    self.observeMenuCloseAndReCollapse(expectedAppPID: targetApp.processIdentifier, zoneToCollapse: item.configuredZone)
                } else {
                    // Arm 8.0s auto-collapse fallback on MainActor
                    StatusItemCoordinator.shared.scheduleAutoCollapseTimer(timeout: 8.0)
                }
            }
        }
    }
    
    // MARK: - Ensure Item Visible On Screen (Function 2/4)
    /// If item is currently pushed offscreen by a divider (X < 0), temporarily expands the hidden zone
    /// (and always-hidden zone if applicable) and waits for WindowServer layout pass to complete.
    public func ensureItemVisibleOnScreen(item: MenuBarItemDescriptor) async -> CGPoint? {
        if item.currentZone != .visible {
            if !StatusItemCoordinator.shared.isHiddenZoneExpanded {
                StatusItemCoordinator.shared.expandZone(zone: .hidden)
            }
            if item.currentZone == .alwaysHidden || item.configuredZone == .alwaysHidden {
                if !StatusItemCoordinator.shared.isAlwaysHiddenZoneExpanded {
                    StatusItemCoordinator.shared.expandZone(zone: .alwaysHidden)
                }
            }
            try? await Task.sleep(nanoseconds: 80_000_000) // 80ms layout settle
        }
        
        // Re-read window bounds from WindowServer
        if let currentBounds = WindowServerBridge.shared.getWindowBounds(windowId: item.windowId) {
            if currentBounds.origin.x >= 0 && currentBounds.origin.y >= 0 {
                return CGPoint(x: currentBounds.midX, y: currentBounds.midY)
            }
        }
        
        if item.frame.origin.x >= 0 {
            return CGPoint(x: item.frame.midX, y: item.frame.midY)
        }
        
        return nil
    }
    
    // MARK: - Synthesize Click Events (Function 3/4)
    /// Dispatches a fast LeftMouseDown + LeftMouseUp pair tagged with Furl's event tag (0x4655524C).
    public func synthesizeClickEvents(at point: CGPoint) {
        guard let mouseDown = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ),
        let mouseUp = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { return }
        
        mouseDown.setIntegerValueField(.eventSourceUserData, value: MouseDragSimulator.furlEventTag)
        mouseUp.setIntegerValueField(.eventSourceUserData, value: MouseDragSimulator.furlEventTag)
        
        mouseDown.post(tap: .cghidEventTap)
        usleep(10_000) // 10ms click duration
        mouseUp.post(tap: .cghidEventTap)
        
        LoggerService.shared.log(level: .debug, category: "ClickDelegator", message: "Synthesized click at \(point).")
    }
    
    // MARK: - Observe Menu Close & Re-Collapse (Function 4/4)
    /// Registers an AXObserver for `kAXMenuClosedNotification` paired with an 8.0-second watchdog
    /// to handle custom popovers that do not post standard menu notifications.
    public func observeMenuCloseAndReCollapse(expectedAppPID: pid_t, zoneToCollapse: MenuBarZone = .hidden) {
        // Prevent memory/runloop leak by clearing prior observer if one is still active
        cleanUpActiveObserver()
        
        // Arm 8.0s safety watchdog timer (covers NSPopover, web-based Electron apps, or hang)
        let watchdog = DispatchWorkItem { [weak self] in
            LoggerService.shared.log(level: .info, category: "ClickDelegator", message: "Watchdog timer fired (8.0s). Forcing zone collapse.")
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.collapseZone(zone: zoneToCollapse)
            }
            Task { @MainActor [weak self] in
                self?.cleanUpActiveObserver()
            }
        }
        self.watchdogTimer = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0, execute: watchdog)
        
        var observer: AXObserver?
        let callback: AXObserverCallback = { (observer, element, notification, refcon) in
            LoggerService.shared.log(level: .info, category: "ClickDelegator", message: "Detected menu closed notification. Re-collapsing zone.")
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.collapseZone(zone: .hidden)
                StatusItemCoordinator.shared.collapseZone(zone: .alwaysHidden)
                Task { @MainActor in
                    ClickDelegator.shared.cleanUpActiveObserver()
                }
            }
        }
        
        let error = AXObserverCreate(expectedAppPID, callback, &observer)
        guard error == .success, let axObserver = observer else {
            return
        }
        
        let appElement = AXUIElementCreateApplication(expectedAppPID)
        AXObserverAddNotification(axObserver, appElement, kAXMenuClosedNotification as CFString, nil)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(axObserver), .commonModes)
        
        self.activeMenuObserver = axObserver
        self.observedElement = appElement
    }
    
    // Helper to unregister observer and avoid memory / runloop leaks
    public func cleanUpActiveObserver() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
        
        if let observer = activeMenuObserver, let element = observedElement {
            AXObserverRemoveNotification(observer, element, kAXMenuClosedNotification as CFString)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.activeMenuObserver = nil
            self.observedElement = nil
        }
    }
}
