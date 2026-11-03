//
//  GlobalEventTapMonitor.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Installs low-level CGEventTap to monitor mouse movement, empty space clicks,
//               and scroll wheel events over the menu bar. Filters Furl synthetic events (0x4655524C)
//               and automatically re-enables tap on WindowServer timeout (tapDisabledByTimeout).
//

import Cocoa
import CoreGraphics

public final class GlobalEventTapMonitor {
    public static let shared = GlobalEventTapMonitor()
    
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var hoverTimer: DispatchWorkItem?
    private var isMouseCurrentlyInMenuBar: Bool = false
    
    // Performance Optimization: Cache menu bar bounds in Quartz coordinate space to avoid IPC on 120Hz/1000Hz mouse move
    private var cachedMenuBarRects: [CGRect] = []
    private var screenChangeObserver: Any?
    private var isReenablingTap: Bool = false
    
    private init() {
        updateCachedMenuBarRects()
    }
    
    public func updateCachedMenuBarRects() {
        var rects: [CGRect] = []
        for screen in NSScreen.screens {
            let quartzFrame = WindowServerBridge.shared.convertToQuartzCoordinates(screen: screen)
            let menuBarHeight = WindowServerBridge.shared.getMenuBarHeight(for: screen)
            let rect = CGRect(
                x: quartzFrame.origin.x,
                y: quartzFrame.origin.y,
                width: quartzFrame.width,
                height: menuBarHeight
            )
            rects.append(rect)
        }
        self.cachedMenuBarRects = rects
    }
    
    // MARK: - Start Monitoring (Function 1/9)
    /// Creates and enables a low-level passive CGEventTap for mouse moves, left/right clicks, and scrolls.
    public func startMonitoring() -> Bool {
        guard eventTap == nil else { return true }
        
        let eventMask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue) |
                                     (1 << CGEventType.leftMouseDown.rawValue) |
                                     (1 << CGEventType.rightMouseDown.rawValue) |
                                     (1 << CGEventType.scrollWheel.rawValue)
        
        // Pass self pointer as refcon
        let selfPointer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        
        let callback: CGEventTapCallBack = { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
            guard let refcon = refcon else { return Unmanaged.passRetained(event) }
            let monitor = Unmanaged<GlobalEventTapMonitor>.fromOpaque(refcon).takeUnretainedValue()
            return monitor.handleEvent(proxy: proxy, type: type, event: event)
        }
        
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: selfPointer
        ) else {
            LoggerService.shared.log(level: .error, category: "EventTap", message: "Failed to create CGEventTap. Check Accessibility permissions.")
            return false
        }
        
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        
        self.eventTap = tap
        self.runLoopSource = source
        
        updateCachedMenuBarRects()
        self.screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCachedMenuBarRects()
        }
        
        LoggerService.shared.log(level: .info, category: "EventTap", message: "CGEventTap successfully installed.")
        return true
    }
    
    // MARK: - Stop Monitoring (Function 2/9)
    /// Disables and frees the active event tap and run loop source.
    public func stopMonitoring() {
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
            self.screenChangeObserver = nil
        }
        
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            self.eventTap = nil
            self.runLoopSource = nil
            invalidateHoverTimer()
            LoggerService.shared.log(level: .info, category: "EventTap", message: "CGEventTap disabled.")
        }
    }
    
    // MARK: - Handle Event Dispatcher (Function 3/9)
    /// Filters out events synthesized by Furl (tag 0x4655524C), auto-re-enables tap on timeout, and routes user inputs.
    public func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Guard 1: Auto-recover if WindowServer temporarily disabled tap due to event dispatch timeout
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if eventTap != nil, !isReenablingTap {
                isReenablingTap = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard let self = self, let tap = self.eventTap else { return }
                    CGEvent.tapEnable(tap: tap, enable: true)
                    self.isReenablingTap = false
                    LoggerService.shared.log(level: .warning, category: "EventTap", message: "Event tap re-enabled after throttle backoff.")
                }
            }
            return Unmanaged.passRetained(event)
        }
        
        // Guard 2: Filter out Furl's own synthetic events to prevent infinite loops
        let tag = event.getIntegerValueField(.eventSourceUserData)
        if tag == MouseDragSimulator.furlEventTag {
            return Unmanaged.passRetained(event)
        }
        
        let location = event.location
        
        switch type {
        case .mouseMoved:
            handleMouseMove(point: location)
            
        case .leftMouseDown:
            handleMouseClick(point: location, button: .left)
            
        case .rightMouseDown:
            handleMouseClick(point: location, button: .right)
            
        case .scrollWheel:
            handleScroll(event: event)
            
        default:
            break
        }
        
        return Unmanaged.passRetained(event)
    }
    
    // MARK: - Check Point in Menu Bar (Function 4/9)
    /// Verifies if a Quartz point falls within cached menu bar bounds (Zero IPC on mouseMoved loop).
    public func isPointInMenuBar(point: CGPoint) -> Bool {
        for rect in cachedMenuBarRects {
            if rect.contains(point) {
                return true
            }
        }
        return false
    }
    
    // MARK: - Check Mouse Inside Menu Bar (Function 5/9)
    /// Validates whether the event's mouse location is currently inside the menu bar.
    public func isMouseInsideMenuBar(event: CGEvent) -> Bool {
        return isPointInMenuBar(point: event.location)
    }
    
    // MARK: - Handle Mouse Move (300ms Hover) (Function 6/9)
    /// Implements 300ms hover debounce to auto-expand the hidden zone if enabled in preferences.
    public func handleMouseMove(point: CGPoint) {
        let inside = isPointInMenuBar(point: point)
        
        if inside && !isMouseCurrentlyInMenuBar {
            isMouseCurrentlyInMenuBar = true
            
            // Only trigger if hover behavior is enabled
            let behavior = AppConfiguration.shared.showBehavior
            if behavior == .hover || behavior == .clickOrHover {
                let delay = AppConfiguration.shared.hoverActivationDelay
                let workItem = DispatchWorkItem { [weak self] in
                    guard self?.isMouseCurrentlyInMenuBar == true else { return }
                    DispatchQueue.main.async {
                        StatusItemCoordinator.shared.expandZone(zone: .hidden)
                    }
                }
                self.hoverTimer = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
            }
        } else if !inside && isMouseCurrentlyInMenuBar {
            isMouseCurrentlyInMenuBar = false
            invalidateHoverTimer()
        }
    }
    
    // MARK: - Handle Mouse Click (Function 7/9)
    /// Detects clicking on empty space in the menu bar to toggle the hidden zone.
    public func handleMouseClick(point: CGPoint, button: CGMouseButton) {
        guard isPointInMenuBar(point: point), let screen = NSScreen.main else { return }
        
        // Check if user clicked empty space
        if LayoutEngine.shared.isPointInEmptySpace(point: point, screen: screen) {
            let behavior = AppConfiguration.shared.showBehavior
            if behavior == .click || behavior == .clickOrHover {
                DispatchQueue.main.async {
                    StatusItemCoordinator.shared.toggleHiddenZone()
                }
            }
        }
    }
    
    // MARK: - Handle Scroll (Function 8/9)
    /// Expands or collapses hidden items based on vertical or horizontal scroll gestures over the menu bar.
    public func handleScroll(event: CGEvent) {
        guard isPointInMenuBar(point: event.location) else { return }
        guard AppConfiguration.shared.showBehavior == .scroll else { return }
        
        let deltaY = event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
        if deltaY > 1.0 {
            // Scroll down: expand
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.expandZone(zone: .hidden)
            }
        } else if deltaY < -1.0 {
            // Scroll up: collapse
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.collapseZone(zone: .hidden)
            }
        }
    }
    
    // MARK: - Invalidate Hover Timer (Function 9/9)
    /// Cancels active hover debounce timer.
    public func invalidateHoverTimer() {
        hoverTimer?.cancel()
        hoverTimer = nil
    }
}
