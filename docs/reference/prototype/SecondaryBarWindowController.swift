//
//  SecondaryBarWindowController.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Controls presentation, dismissal, positioning, and item rendering
//               for the floating Secondary Menu Bar panel beneath the main menu bar.
//               Supports Retina 2x captured icon rendering (BAR-02) and automatic notch avoidance.
//

import Cocoa
import SwiftUI

public final class SecondaryBarWindowController: NSWindowController {
    public static let shared = SecondaryBarWindowController()
    
    private var panel: SecondaryBarPanel?
    public private(set) var isVisible: Bool = false
    private var displayedItems: [MenuBarItemDescriptor] = []
    private var clickOutsideMonitor: Any?
    
    private init() {
        super.init(window: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Present Secondary Bar (Function 1/4)
    /// Positions and animates the floating secondary bar beneath the main menu bar.
    public func presentSecondaryBar(screen: NSScreen, items: [MenuBarItemDescriptor]) {
        self.displayedItems = items
        let frame = calculatePanelFrame(screen: screen, itemCount: items.count)
        
        let secondaryPanel = SecondaryBarPanel(contentRect: frame)
        let hostingView = NSHostingView(rootView: SecondaryBarContentView(items: items))
        secondaryPanel.contentView = hostingView
        
        self.panel = secondaryPanel
        self.window = secondaryPanel
        
        secondaryPanel.orderFront(nil)
        MenuBarAnimationEngine.shared.animateSecondaryBarPresentation(panel: secondaryPanel, targetFrame: frame, isPresenting: true)
        
        self.isVisible = true
        
        // Install global click-outside monitor to auto-dismiss ephemeral secondary bar
        if clickOutsideMonitor == nil {
            self.clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.dismissSecondaryBar()
                }
            }
        }
        
        LoggerService.shared.log(level: .info, category: "SecondaryBar", message: "Presented secondary bar with spring motion.")
    }
    
    // MARK: - Dismiss Secondary Bar (Function 2/4)
    /// Fades out and slides up the secondary bar panel using spring animation.
    public func dismissSecondaryBar() {
        guard let panel = panel, isVisible else { return }
        
        if let monitor = self.clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            self.clickOutsideMonitor = nil
        }
        
        MenuBarAnimationEngine.shared.animateSecondaryBarPresentation(panel: panel, targetFrame: panel.frame, isPresenting: false) { [weak self] in
            Task { @MainActor [weak self] in
                panel.orderOut(nil)
                self?.panel = nil
                self?.window = nil
                self?.isVisible = false
            }
        }
        
        LoggerService.shared.log(level: .info, category: "SecondaryBar", message: "Dismissed secondary bar.")
    }
    
    // MARK: - Calculate Panel Frame (Function 3/4)
    /// Computes panel width, height (34pt), and horizontal position avoiding Notch obstructions.
    public func calculatePanelFrame(screen: NSScreen, itemCount: Int) -> NSRect {
        let itemWidth: CGFloat = 28.0
        let spacing: CGFloat = 8.0
        let padding: CGFloat = 12.0
        let height: CGFloat = 34.0
        
        let totalWidth = (CGFloat(itemCount) * itemWidth) + (CGFloat(max(0, itemCount - 1)) * spacing) + (padding * 2)
        let menuBarHeight = WindowServerBridge.shared.getMenuBarHeight(for: screen)
        
        // Position directly under the menu bar, aligned to the right side
        var x = screen.frame.maxX - totalWidth - 20.0
        let y = screen.frame.maxY - menuBarHeight - height - 4.0
        
        // Notch avoidance: If right side encroaches notch center, shift left
        if let auxWidth = screen.auxiliaryTopLeftArea?.width, auxWidth > 0 {
            let notchRightEdge = screen.frame.width - (screen.auxiliaryTopRightArea?.width ?? 0)
            if x < notchRightEdge && (x + totalWidth) > auxWidth {
                x = min(x, auxWidth - totalWidth - 10.0)
            }
        }
        
        // Clamp x to stay securely within screen display boundaries
        x = max(screen.frame.origin.x + 10.0, min(x, screen.frame.maxX - totalWidth - 10.0))
        
        return NSRect(x: x, y: y, width: totalWidth, height: height)
    }
    
    // MARK: - Update Items List (Function 4/4)
    /// Refreshes displayed item list in the active SwiftUI hosting view.
    public func updateItemsList(items: [MenuBarItemDescriptor]) {
        self.displayedItems = items
        guard let panel = panel else { return }
        panel.contentView = NSHostingView(rootView: SecondaryBarContentView(items: items))
    }
}

// MARK: - SwiftUI View for Secondary Bar Content
struct SecondaryBarContentView: View {
    let items: [MenuBarItemDescriptor]
    
    var body: some View {
        HStack(spacing: 8) {
            ForEach(items) { item in
                Button(action: {
                    ClickDelegator.shared.delegateClick(item: item)
                    SecondaryBarWindowController.shared.dismissSecondaryBar()
                }) {
                    SecondaryBarItemIconView(item: item)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(item.itemTitle)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.15), radius: 6, x: 0, y: 2)
        )
    }
}

// MARK: - Item Icon View with Image / Symbol Rendering
struct SecondaryBarItemIconView: View {
    let item: MenuBarItemDescriptor
    
    var body: some View {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleIdentifier).first,
           let appIcon = app.icon {
            Image(nsImage: appIcon)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "app.badge")
                .resizable()
                .scaledToFit()
                .foregroundColor(.primary)
        }
    }
}
