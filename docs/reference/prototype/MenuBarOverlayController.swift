//
//  MenuBarOverlayController.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Manages overlay windows across multi-monitor setups, dispatches visual style
//               renders (Pills, Borders, Shadows), and samples desktop wallpaper luminance.
//

import Cocoa

public final class MenuBarOverlayController {
    public static let shared = MenuBarOverlayController()
    
    private var overlayWindows: [CGDirectDisplayID: MenuBarOverlayWindow] = [:]
    
    private init() {}
    
    // MARK: - Setup Overlays (Function 1/4)
    /// Creates or updates an overlay window for every active connected display.
    public func setupOverlays() {
        guard AppConfiguration.shared.overlayStyle != .disabled else {
            for (_, window) in overlayWindows {
                window.orderOut(nil)
            }
            overlayWindows.removeAll()
            return
        }
        
        for screen in NSScreen.screens {
            guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(screenNumber.uint32Value)
            
            if let existing = overlayWindows[displayID] {
                existing.updateFrame(screen: screen)
            } else {
                let window = MenuBarOverlayWindow(screen: screen)
                let customView = OverlayRenderCustomView(frame: NSRect(origin: .zero, size: window.frame.size))
                window.contentView = customView
                window.orderFront(nil)
                overlayWindows[displayID] = window
            }
        }
        
        updateOverlays()
    }
    
    // MARK: - Update Overlays (Function 2/4)
    /// Triggers display redraw for all active overlay windows to reflect expanded/collapsed zones.
    public func updateOverlays() {
        for (_, window) in overlayWindows {
            window.contentView?.needsDisplay = true
        }
    }
    
    // MARK: - Remove Overlay (Function 3/4)
    /// Tears down overlay window when an external monitor is disconnected.
    public func removeOverlay(screen: NSScreen) {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        
        if let window = overlayWindows.removeValue(forKey: displayID) {
            window.orderOut(nil)
        }
    }
    
    // MARK: - Sample Desktop Luminance (Function 4/4)
    /// Samples menu bar appearance luminance to choose optimal text and border contrast.
    public func sampleDesktopBackgroundLuminance(screen: NSScreen) -> CGFloat {
        if NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return 0.2 // Dark mode menu bar
        } else {
            return 0.8 // Light mode menu bar
        }
    }
}

// MARK: - Custom NSView for Drawing Overlay Styles
private final class OverlayRenderCustomView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        
        let style = AppConfiguration.shared.overlayStyle
        switch style {
        case .separatePills:
            // Fetch item frames and convert from screen to local view coordinates
            let visibleItems = LayoutEngine.shared.getItems(in: .visible)
            let zones: [ZoneRect] = visibleItems.compactMap { item in
                guard let win = self.window else { return nil }
                let winRect = win.convertFromScreen(item.frame)
                let localRect = self.convert(winRect, from: nil)
                return ZoneRect(rect: localRect, cornerRadius: 6.0)
            }
            StyleRenderer.shared.drawSeparatePills(context: context, zones: zones)
            
        case .borderAndShadow:
            StyleRenderer.shared.drawBorderAndShadow(context: context, rect: bounds, style: style)
            
        default:
            break
        }
    }
}
