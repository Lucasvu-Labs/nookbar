//
//  SecondaryBarPanel.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Custom NSPanel subclass for the floating Secondary Menu Bar.
//               Configured with .nonactivatingPanel so it never steals keyboard focus
//               from the active foreground application.
//

import Cocoa

public final class SecondaryBarPanel: NSPanel {
    
    // MARK: - Initializer (Function 1/3)
    /// Creates a borderless, floating, non-activating panel positioned directly beneath the main menu bar.
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.hidesOnDeactivate = false
    }
    
    // MARK: - Key Window Overrides (Function 2/3)
    /// Prevents the secondary bar from ever becoming the key window, preserving user focus in foreground apps.
    public override var canBecomeKey: Bool {
        return false
    }
    
    // MARK: - Main Window Overrides (Function 3/3)
    /// Prevents the panel from becoming the main window.
    public override var canBecomeMain: Bool {
        return false
    }
}
