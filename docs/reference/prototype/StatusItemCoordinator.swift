//
//  StatusItemCoordinator.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Orchestrates NSStatusItem divider lifecycle, master button interaction,
//               zone expansion/collapse mechanics, Notch collision checks, and auto-collapse timers.
//               Integrates crash recovery safety checks and dynamic Notch heights.
//

import Cocoa
import ObjectiveC.runtime

public enum MenuBarZone: String, Codable, CaseIterable {
    case visible = "visible"
    case hidden = "hidden"
    case alwaysHidden = "alwaysHidden"
}

@MainActor
public final class StatusItemCoordinator: NSObject {
    public static let shared = StatusItemCoordinator()
    
    // MARK: - Status Items & Dividers
    public private(set) var masterStatusItem: NSStatusItem?
    public private(set) var hiddenDividerItem: NSStatusItem?
    public private(set) var alwaysHiddenDividerItem: NSStatusItem?
    
    // MARK: - State
    public private(set) var isHiddenZoneExpanded: Bool = false
    public private(set) var isAlwaysHiddenZoneExpanded: Bool = false
    private var autoCollapseWorkItem: DispatchWorkItem?
    
    private override init() {
        super.init()
    }
    
    // MARK: - Status Items Setup (Function 1/20)
    /// Initializes the master trigger status item and both variable-length dividers in the system status bar.
    /// Evaluates crash recovery flags from SafetyRecoveryManager to ensure user icons are never trapped.
    public func setupStatusItems() {
        LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Setting up status items and dividers.")
        
        // Step 1: Create master item (fixed icon at visible zone boundary)
        let master = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureMasterButton(item: master)
        self.masterStatusItem = master
        
        // Step 2: Create hidden zone divider item (Priority: 2000, sits to the right of always-hidden)
        let hiddenDivider = createDividerStatusItem(priority: 2000, tag: "com.lucasvulabs.furl.divider.hidden")
        configureDividerView(item: hiddenDivider, initialLength: 0.0)
        self.hiddenDividerItem = hiddenDivider
        
        // Step 3: Create always-hidden zone divider item (Priority: 1000, sits furthest left)
        let alwaysHiddenDivider = createDividerStatusItem(priority: 1000, tag: "com.lucasvulabs.furl.divider.alwaysHidden")
        configureDividerView(item: alwaysHiddenDivider, initialLength: 0.0)
        self.alwaysHiddenDividerItem = alwaysHiddenDivider
        
        // Step 4: Check if previous termination was abnormal (Crash Recovery Gate)
        if SafetyRecoveryManager.shared.shouldStartWithAllZonesRevealed {
            expandZone(zone: .hidden)
            expandZone(zone: .alwaysHidden)
            LoggerService.shared.log(
                level: .fault,
                category: "StatusItemCoordinator",
                message: "Emergency startup executed: All zones revealed to guarantee icon accessibility after crash."
            )
        } else {
            // Normal startup: start in clean collapsed mode
            collapseZone(zone: .hidden)
            collapseZone(zone: .alwaysHidden)
        }
    }
    
    // MARK: - Create Divider Status Item (Function 2/20)
    /// Creates an NSStatusItem with a specific internal priority using private runtime selector
    /// `_statusItemWithLength:withPriority:` if available, falling back safely to standard creation.
    public func createDividerStatusItem(priority: Int, tag: String) -> NSStatusItem {
        let statusBar = NSStatusBar.system
        let selector = NSSelectorFromString("_statusItemWithLength:withPriority:")
        
        if statusBar.responds(to: selector) {
            typealias StatusItemFunc = @convention(c) (AnyObject, Selector, CGFloat, Int) -> NSStatusItem
            let implementation = class_getMethodImplementation(type(of: statusBar), selector)
            let function = unsafeBitCast(implementation, to: StatusItemFunc.self)
            let item = function(statusBar, selector, 0.0, priority)
            item.autosaveName = tag
            return item
        } else {
            let item = statusBar.statusItem(withLength: 0.0)
            item.autosaveName = tag
            return item
        }
    }
    
    // MARK: - Configure Divider View (Function 3/20)
    /// Configures the divider item's button or custom view to be completely transparent and non-responsive to user events.
    public func configureDividerView(item: NSStatusItem, initialLength: CGFloat) {
        item.length = initialLength
        if let button = item.button {
            button.image = nil
            button.title = ""
            button.isTransparent = true
            button.wantsLayer = true
            button.layer?.backgroundColor = NSColor.clear.cgColor
            button.isEnabled = false
        }
    }
    
    // MARK: - Configure Master Button (Function 4/20)
    /// Sets up master menu item icon, image rendering mode, tooltips, and click target.
    public func configureMasterButton(item: NSStatusItem) {
        guard let button = item.button else { return }
        
        updateMasterButtonIcon(isExpanded: false)
        button.target = self
        button.action = #selector(handleMasterItemClickAction(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Furl - Click to toggle hidden items (Right-click for options)"
    }
    
    // MARK: - Handle Master Item Click (Function 5/20)
    /// Handles left, right, or option clicks on the master button.
    @objc private func handleMasterItemClickAction(_ sender: NSStatusBarButton) {
        guard let currentEvent = NSApp.currentEvent else { return }
        handleMasterItemClick(button: sender, event: currentEvent)
    }
    
    public func handleMasterItemClick(button: NSStatusBarButton, event: NSEvent) {
        if event.type == .rightMouseUp || (event.modifierFlags.contains(.control) && event.type == .leftMouseUp) {
            presentContextMenu(event: event)
        } else if event.modifierFlags.contains(.option) {
            toggleAlwaysHiddenZone()
        } else {
            toggleHiddenZone()
        }
    }
    
    // MARK: - Toggle Hidden Zone (Function 6/20)
    /// Toggles the primary hidden status bar zone between expanded and collapsed states.
    public func toggleHiddenZone() {
        if isHiddenZoneExpanded {
            collapseZone(zone: .hidden)
        } else {
            expandZone(zone: .hidden)
        }
    }
    
    // MARK: - Toggle Always Hidden Zone (Function 7/20)
    /// Toggles the secondary always-hidden zone between expanded and collapsed states.
    public func toggleAlwaysHiddenZone() {
        if isAlwaysHiddenZoneExpanded {
            collapseZone(zone: .alwaysHidden)
        } else {
            expandZone(zone: .alwaysHidden)
        }
    }
    
    // MARK: - Expand Zone (Function 8/20)
    /// Smoothly animates divider length to 1.0pt via MenuBarAnimationEngine, revealing items with Spring easing.
    public func expandZone(zone: MenuBarZone) {
        switch zone {
        case .hidden:
            guard let divider = hiddenDividerItem else { return }
            let current = divider.length
            MenuBarAnimationEngine.shared.animateDividerLength(item: divider, from: current, to: 1.0, duration: 0.22)
            isHiddenZoneExpanded = true
            updateMasterButtonIcon(isExpanded: true)
            scheduleAutoCollapseTimer(timeout: AppConfiguration.shared.autoCollapseDelay)
            LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Hidden zone expanding with 120Hz Spring animation.")
        case .alwaysHidden:
            guard let divider = alwaysHiddenDividerItem else { return }
            let current = divider.length
            MenuBarAnimationEngine.shared.animateDividerLength(item: divider, from: current, to: 1.0, duration: 0.22)
            isAlwaysHiddenZoneExpanded = true
            scheduleAutoCollapseTimer(timeout: AppConfiguration.shared.autoCollapseDelay)
            LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Always-Hidden zone expanding with 120Hz Spring animation.")
        case .visible:
            break
        }
        
        MenuBarOverlayController.shared.updateOverlays()
    }
    
    // MARK: - Collapse Zone (Function 9/20)
    /// Smoothly animates divider length to (maxScreenWidth + 500pt) via MenuBarAnimationEngine, pushing items offscreen (X < 0).
    public func collapseZone(zone: MenuBarZone) {
        let maxScreenWidth = NSScreen.screens.map { $0.frame.width }.max() ?? 1920.0
        let collapseLength = maxScreenWidth + 500.0
        
        switch zone {
        case .hidden:
            guard let divider = hiddenDividerItem else { return }
            let current = divider.length
            MenuBarAnimationEngine.shared.animateDividerLength(item: divider, from: current, to: collapseLength, duration: 0.20)
            isHiddenZoneExpanded = false
            updateMasterButtonIcon(isExpanded: false)
            invalidateAutoCollapseTimer()
            LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Hidden zone collapsing with 120Hz Spring animation.")
        case .alwaysHidden:
            guard let divider = alwaysHiddenDividerItem else { return }
            let current = divider.length
            MenuBarAnimationEngine.shared.animateDividerLength(item: divider, from: current, to: collapseLength, duration: 0.20)
            isAlwaysHiddenZoneExpanded = false
            invalidateAutoCollapseTimer()
            LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Always-Hidden zone collapsing with 120Hz Spring animation.")
        case .visible:
            break
        }
        
        MenuBarOverlayController.shared.updateOverlays()
    }
    
    // MARK: - Collapse All Dividers Instantly (Function 10/20)
    /// Instantly resets all dividers to 0.0pt for crash prevention or shutdown.
    public func collapseAllDividersInstantly() {
        hiddenDividerItem?.length = 0.0
        alwaysHiddenDividerItem?.length = 0.0
        isHiddenZoneExpanded = false
        isAlwaysHiddenZoneExpanded = false
        invalidateAutoCollapseTimer()
    }
    
    // MARK: - Notch / Menu Collision Check (Function 11/20)
    /// Determines whether the currently expanded items collide with a MacBook Notch or left app main menu.
    public func isNotchOrMenuOverflowing(screen: NSScreen) -> Bool {
        let leftEdgeAppMenu = WindowServerBridge.shared.getLeftAppMenuRightEdge(screen: screen)
        let totalItemsWidth = LayoutEngine.shared.calculateTotalWidth(for: .hidden) + LayoutEngine.shared.calculateTotalWidth(for: .visible)
        let rightEdgeAvailable = screen.frame.width - totalItemsWidth
        
        // Correct Notch collision: Items expand leftward from screen.frame.maxX, hitting the right edge of the physical notch
        if let auxRight = screen.auxiliaryTopRightArea?.width, auxRight > 0 {
            let notchRightEdge = screen.frame.width - auxRight
            if rightEdgeAvailable <= notchRightEdge {
                return true
            }
        }
        
        return rightEdgeAvailable <= (leftEdgeAppMenu + 24.0)
    }
    
    // MARK: - Schedule Auto Collapse Timer (Function 12/20)
    /// Cancels previous auto-collapse work item and schedules a new one with the given timeout.
    public func scheduleAutoCollapseTimer(timeout: TimeInterval) {
        invalidateAutoCollapseTimer()
        guard timeout > 0 else { return }
        
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let mouseLocation = NSEvent.mouseLocation
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 1080.0
            let quartzPoint = CGPoint(x: mouseLocation.x, y: primaryHeight - mouseLocation.y)
            
            // Check if active popup menu is open before collapsing
            let isMenuOpen = NSApp.windows.contains(where: { $0.isVisible && $0.className.contains("Menu") })
            
            if !GlobalEventTapMonitor.shared.isPointInMenuBar(point: quartzPoint) && !isMenuOpen {
                self.collapseZone(zone: .hidden)
                self.collapseZone(zone: .alwaysHidden)
            } else {
                self.scheduleAutoCollapseTimer(timeout: 2.0)
            }
        }
        
        self.autoCollapseWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: workItem)
    }
    
    // MARK: - Invalidate Auto Collapse Timer (Function 13/20)
    /// Cancels pending auto-collapse dispatch work item.
    public func invalidateAutoCollapseTimer() {
        autoCollapseWorkItem?.cancel()
        autoCollapseWorkItem = nil
    }
    
    // MARK: - Update Master Button Icon (Function 14/20)
    /// Sets SF Symbol icon and animates 180° rotation via MenuBarAnimationEngine.
    public func updateMasterButtonIcon(isExpanded: Bool) {
        guard let button = masterStatusItem?.button else { return }
        
        let symbolName = "chevron.left"
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Furl Toggle")?.withSymbolConfiguration(config)
        image?.isTemplate = true
        
        button.image = image
        button.imagePosition = .imageOnly
        
        // Trigger smooth 180-degree spring rotation
        MenuBarAnimationEngine.shared.animateMasterChevron(button: button, isExpanded: isExpanded)
    }
    
    // MARK: - Handle Screen Parameters Changed (Function 15/20)
    /// Re-evaluates screen widths, notch clearance, and divider lengths when monitor configuration changes.
    @objc public func handleScreenParametersChanged() {
        LoggerService.shared.log(level: .info, category: "StatusItemCoordinator", message: "Screen parameters changed. Re-evaluating divider lengths.")
        
        if !isHiddenZoneExpanded {
            collapseZone(zone: .hidden)
        }
        if !isAlwaysHiddenZoneExpanded {
            collapseZone(zone: .alwaysHidden)
        }
        
        MenuBarOverlayController.shared.setupOverlays()
    }
    
    // MARK: - Present Context Menu (Function 16/20)
    /// Displays native context menu when right-clicking master button.
    public func presentContextMenu(event: NSEvent) {
        let menu = NSMenu(title: "Furl Options")
        
        let settingsItem = NSMenuItem(title: "Preferences...", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        let showAllItem = NSMenuItem(title: "Show All Items", action: #selector(showAllAction), keyEquivalent: "a")
        showAllItem.target = self
        menu.addItem(showAllItem)
        
        let secondaryBarItem = NSMenuItem(title: "Open Secondary Bar", action: #selector(openSecondaryBarAction), keyEquivalent: "b")
        secondaryBarItem.target = self
        menu.addItem(secondaryBarItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: "Quit Furl", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        masterStatusItem?.menu = menu
        masterStatusItem?.button?.performClick(nil)
        masterStatusItem?.menu = nil
    }
    
    // MARK: - Open Settings Action (Function 17/20)
    @objc public func openSettingsAction() {
        NSApp.activate(ignoringOtherApps: true)
        if #available(macOS 13.0, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }
    
    // MARK: - Show All Action (Function 18/20)
    @objc public func showAllAction() {
        expandZone(zone: .hidden)
        expandZone(zone: .alwaysHidden)
    }
    
    // MARK: - Open Secondary Bar Action (Function 19/20)
    @objc public func openSecondaryBarAction() {
        guard let screen = NSScreen.main else { return }
        let items = LayoutEngine.shared.getItems(in: .hidden)
        SecondaryBarWindowController.shared.presentSecondaryBar(screen: screen, items: items)
    }
    
    // MARK: - Quit Action (Function 20/20)
    @objc public func quitAction() {
        NSApplication.shared.terminate(nil)
    }
}
