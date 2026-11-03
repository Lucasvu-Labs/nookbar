//
//  StyleRenderer.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: CoreGraphics rendering engine for custom visual styling, including rounded capsule
//               pills behind status item clusters, subtle inner borders, drop shadows, and vibrancy.
//

import Cocoa
import CoreGraphics

public struct ZoneRect {
    public let rect: CGRect
    public let cornerRadius: CGFloat
    
    public init(rect: CGRect, cornerRadius: CGFloat = 6.0) {
        self.rect = rect
        self.cornerRadius = cornerRadius
    }
}

public final class StyleRenderer {
    public static let shared = StyleRenderer()
    
    private init() {}
    
    // MARK: - Draw Separate Pills (Function 1/3)
    /// Draws individual capsule pill backgrounds behind distinct groups of status items.
    public func drawSeparatePills(context: CGContext, zones: [ZoneRect]) {
        context.saveGState()
        
        for zone in zones {
            // Add slight padding around item frame
            let pillRect = zone.rect.insetBy(dx: -4.0, dy: -2.0)
            let path = CGPath(roundedRect: pillRect, cornerWidth: zone.cornerRadius, cornerHeight: zone.cornerRadius, transform: nil)
            
            // Fill with subtle translucent glass fill
            context.addPath(path)
            context.setFillColor(NSColor.labelColor.withAlphaComponent(0.08).cgColor)
            context.fillPath()
            
            // Stroke delicate 0.5pt outer border
            context.addPath(path)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.15).cgColor)
            context.setLineWidth(0.5)
            context.strokePath()
        }
        
        context.restoreGState()
    }
    
    // MARK: - Draw Border and Shadow (Function 2/3)
    /// Renders full-width or segmented subtle bottom border and shadow beneath the menu bar.
    public func drawBorderAndShadow(context: CGContext, rect: CGRect, style: OverlayStyleMode) {
        context.saveGState()
        
        // Configure drop shadow before drawing geometry to ensure rasterization
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 4.0, color: NSColor.black.withAlphaComponent(0.06).cgColor)
        
        // Draw bottom accent line
        let lineY = rect.origin.y + 0.5
        context.setStrokeColor(NSColor.separatorColor.withAlphaComponent(0.3).cgColor)
        context.setLineWidth(0.5)
        context.move(to: CGPoint(x: rect.origin.x, y: lineY))
        context.addLine(to: CGPoint(x: rect.maxX, y: lineY))
        context.strokePath()
        
        context.restoreGState()
    }
    
    // MARK: - Apply Vibrancy Material (Function 3/3)
    /// Configures an NSVisualEffectView with system blur material and state.
    public func applyVibrancyMaterial(view: NSVisualEffectView, material: NSVisualEffectView.Material = .menu) {
        view.material = material
        view.blendingMode = .withinWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 8.0
        view.layer?.masksToBounds = true
    }
}
