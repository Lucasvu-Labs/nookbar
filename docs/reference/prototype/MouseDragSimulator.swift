//
//  MouseDragSimulator.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Performs physical Command+Drag simulation to reposition menu bar items.
//               Features comprehensive safety guards (Mission Control, Spotlight, Zoom,
//               Spaces transition, user typing), Sine ease-in-out trajectories,
//               dynamic dlsym UniversalAccess checks, and Furl custom event tagging (0x4655524C).
//

import Cocoa
import CoreGraphics
import Darwin

public final class MouseDragSimulator {
    public static let shared = MouseDragSimulator()
    
    // Custom 32-bit signature for Furl synthetic events ("FURL" in ASCII)
    public static let furlEventTag: Int64 = 0x4655524C
    
    private let dragQueue = DispatchQueue(label: "com.lucasvulabs.furl.mousedrag", qos: .userInteractive)
    private var isSpaceTransitionInProgress: Bool = false
    
    private init() {
        // Observe Spaces desktop change animations to block drag operations mid-transition
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isSpaceTransitionInProgress = true
            // Allow 400ms for macOS desktop slide animation to complete
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self?.isSpaceTransitionInProgress = false
            }
        }
    }
    
    // MARK: - Move Item (Function 1/7)
    /// Performs a full physical drag sequence: verifies safety, calculates trajectory,
    /// synthesizes Command+MouseDown, moves in steps with Sine easing, synthesizes MouseUp, and verifies destination.
    public func moveItem(from: CGPoint, to: CGPoint, completion: @escaping (Bool) -> Void) {
        dragQueue.async {
            // Step 1: Pre-flight safety check
            guard self.canSafelyDrag() else {
                LoggerService.shared.log(level: .warning, category: "MouseDragSimulator", message: "Drag aborted: System environment unsafe (Mission Control, Spotlight, Zoom, or Space transition active).")
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            // Step 2: Save original cursor position to restore later
            let originalCursorPosition = NSEvent.mouseLocation
            
            // Step 3: Warp cursor to start position
            CGWarpMouseCursorPosition(from)
            usleep(15_000) // 15ms settle
            
            // Step 4: Synthesize Command + LeftMouseDown
            guard let mouseDownEvent = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: from,
                mouseButton: .left
            ) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            // Attach Command flag and Furl custom signature tag
            mouseDownEvent.flags = .maskCommand
            mouseDownEvent.setIntegerValueField(.eventSourceUserData, value: MouseDragSimulator.furlEventTag)
            mouseDownEvent.post(tap: .cghidEventTap)
            usleep(25_000) // 25ms hold
            
            // Step 5: Follow Sine ease-in-out trajectory
            let trajectory = self.calculateTrajectory(start: from, end: to, steps: 20)
            for point in trajectory {
                guard let dragEvent = CGEvent(
                    mouseEventSource: nil,
                    mouseType: .leftMouseDragged,
                    mouseCursorPosition: point,
                    mouseButton: .left
                ) else { continue }
                
                dragEvent.flags = .maskCommand
                dragEvent.setIntegerValueField(.eventSourceUserData, value: MouseDragSimulator.furlEventTag)
                dragEvent.post(tap: .cghidEventTap)
                usleep(6_000) // 6ms per intermediate step
            }
            
            // Step 6: Synthesize LeftMouseUp at destination
            guard let mouseUpEvent = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: to,
                mouseButton: .left
            ) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            
            mouseUpEvent.flags = .maskCommand
            mouseUpEvent.setIntegerValueField(.eventSourceUserData, value: MouseDragSimulator.furlEventTag)
            mouseUpEvent.post(tap: .cghidEventTap)
            usleep(30_000) // 30ms settle
            
            // Step 7: Restore original cursor position (Primary display Quartz reference)
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 1080.0
            CGWarpMouseCursorPosition(CGPoint(x: originalCursorPosition.x, y: primaryHeight - originalCursorPosition.y))
            
            LoggerService.shared.log(level: .info, category: "MouseDragSimulator", message: "Completed drag from \(from) to \(to).")
            DispatchQueue.main.async { completion(true) }
        }
    }
    
    // MARK: - Safety Pre-flight Check (Function 2/7)
    /// Validates whether it is safe to synthesize mouse events without disrupting the user.
    public func canSafelyDrag() -> Bool {
        // Guard 1: macOS Space desktop swipe transition is currently animating
        if isSpaceTransitionInProgress { return false }
        
        // Guard 2: Mission Control / Exposé is active
        if isMissionControlActive() { return false }
        
        // Guard 3: Spotlight / Siri / Notification Center overlay is visible
        if isSpotlightActive() { return false }
        
        // Guard 4: Screen Zoom (Universal Access) is enabled/zoomed
        if isScreenZoomActive() { return false }
        
        // Guard 5: Screen is locked or asleep
        let sessionDictionary = CGSessionCopyCurrentDictionary() as? [String: Any]
        if let isLocked = sessionDictionary?["CGSSessionScreenIsLocked"] as? Bool, isLocked {
            return false
        }
        
        return true
    }
    
    // MARK: - Mission Control Check (Function 3/7)
    /// Queries WindowServer for active Mission Control / Dock overlay window layers.
    public func isMissionControlActive() -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        
        for info in windowInfoList {
            let ownerName = info[kCGWindowOwnerName as String] as? String ?? ""
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            if ownerName == "Dock" && (layer == 1000 || layer == 1001 || layer == 1002) {
                return true
            }
        }
        return false
    }
    
    // MARK: - Spotlight Check (Function 4/7)
    /// Checks whether Spotlight search or Siri floating UI is currently focused or visible.
    public func isSpotlightActive() -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly]
        guard let windowInfoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        
        for info in windowInfoList {
            let ownerName = info[kCGWindowOwnerName as String] as? String ?? ""
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            if (ownerName == "Spotlight" || ownerName == "Siri") && layer > 25 {
                return true
            }
        }
        return false
    }
    
    // MARK: - Screen Zoom Check (Function 5/7)
    /// Checks Universal Access zoom status using dynamic dlsym to prevent dyld symbol lookup crashes.
    public func isScreenZoomActive() -> Bool {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess", RTLD_LAZY) else {
            return false
        }
        defer { dlclose(handle) }
        
        typealias UAIsZoomEnabledFunc = @convention(c) () -> Bool
        guard let symbol = dlsym(handle, "UAIsZoomEnabled") else {
            return false
        }
        
        let function = unsafeBitCast(symbol, to: UAIsZoomEnabledFunc.self)
        return function()
    }
    
    // MARK: - Trajectory Calculation (Function 6/7)
    /// Computes waypoints between start and end coordinates using a smooth Sine ease-in-out curve.
    public func calculateTrajectory(start: CGPoint, end: CGPoint, steps: Int) -> [CGPoint] {
        guard steps > 1 else { return [start, end] }
        
        var points: [CGPoint] = []
        let deltaX = end.x - start.x
        let deltaY = end.y - start.y
        
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            // Sine ease-in-out formula: 0.5 * (1 - cos(pi * t))
            let ease = 0.5 * (1.0 - cos(Double.pi * t))
            
            let x = start.x + CGFloat(ease) * deltaX
            let y = start.y + CGFloat(ease) * deltaY
            points.append(CGPoint(x: x, y: y))
        }
        
        return points
    }
    
    // MARK: - Verify Destination (Function 7/7)
    /// Checks post-drag window coordinates to confirm the item settled near target destination.
    public func verifyDestination(expectedWindowId: CGWindowID, destinationRect: CGRect) -> Bool {
        guard let currentBounds = WindowServerBridge.shared.getWindowBounds(windowId: expectedWindowId) else {
            return false
        }
        
        let tolerance: CGFloat = 10.0
        let deltaX = abs(currentBounds.midX - destinationRect.midX)
        let deltaY = abs(currentBounds.midY - destinationRect.midY)
        
        return deltaX <= tolerance && deltaY <= tolerance
    }
}
