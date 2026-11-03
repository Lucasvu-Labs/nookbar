//
//  MenuBarOverlayWindow.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Transparent, click-through overlay window positioned directly behind the menu bar
//               status items (at window level .floating or kCGStatusWindowLevel - 1) to render visual styles.
//

import Cocoa

public final class MenuBarOverlayWindow: NSWindow {
    
    // MARK: - Initializer (Function 1/2)
    /// Instantiates a pass-through transparent overlay window spanning the menu bar region of the screen.
    public init(screen: NSScreen) {
        let menuBarHeight: CGFloat = 26.0
        let frame = NSRect(
            x: screen.frame.origin.x,
            y: screen.frame.maxY - menuBarHeight,
            width: screen.frame.width,
            height: menuBarHeight
        )
        
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        
        // Critical: Set window level just below system status items so icons remain clickable
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.ignoresMouseEvents = true // Completely click-through
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.hasShadow = false
    }
    
    // MARK: - Update Frame (Function 2/2)
    /// Synchronizes window geometry when display resolution or arrangement changes.
    public func updateFrame(screen: NSScreen) {
        let menuBarHeight = WindowServerBridge.shared.getMenuBarHeight(for: screen)
        let frame = NSRect(
            x: screen.frame.origin.x,
            y: screen.frame.maxY - menuBarHeight,
            width: screen.frame.width,
            height: menuBarHeight
        )
        self.setFrame(frame, display: true)
    }
}
