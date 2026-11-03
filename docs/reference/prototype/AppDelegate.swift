//
//  AppDelegate.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: App Layer
//  Description: Manages AppKit lifecycle events, coordinates status item initialization,
//               activates background event monitoring taps, registers URL schemes, and installs
//               POSIX termination handlers (SIGTERM, SIGHUP) for graceful system cleanup.
//

import Cocoa
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    
    // MARK: - Properties
    static private(set) var shared: AppDelegate?
    
    let statusItemCoordinator = StatusItemCoordinator.shared
    let permissionManager = PermissionManager.shared
    let eventTapMonitor = GlobalEventTapMonitor.shared
    let triggerEngine = TriggerEngine.shared
    let hotKeyManager = GlobalHotKeyManager.shared
    let router = URLSchemeRouter.shared
    
    private var sigtermSource: DispatchSourceSignal?
    private var sighupSource: DispatchSourceSignal?
    
    // MARK: - Application Lifecycle (Function 1/5)
    /// Entry point after application binary has been loaded and NSApplication is configured.
    /// Performs permission verification, mounts status bar items, and triggers background engines.
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        LoggerService.shared.log(level: .info, category: "AppDelegate", message: "Application finished launching.")
        
        // Step 1: Install POSIX signal traps (SIGTERM, SIGHUP) for graceful termination
        installSignalHandlers()
        
        // Step 2: Register Apple Event Manager handler for custom url scheme (furl://)
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        
        // Step 3: Check required permissions (Accessibility & Screen Recording)
        let hasAccessibility = permissionManager.hasAccessibilityPermission()
        let hasScreenCapture = permissionManager.hasScreenRecordingPermission()
        
        if !hasAccessibility {
            LoggerService.shared.log(level: .warning, category: "Permissions", message: "Accessibility permission missing on launch. Requesting...")
            _ = permissionManager.requestAccessibilityPermission()
        }
        
        if !hasScreenCapture {
            LoggerService.shared.log(level: .info, category: "Permissions", message: "Screen Recording permission not yet granted (optional for visual pHash change triggers).")
        }
        
        // Step 4: Setup Status Item hierarchy (Divider items + Master trigger icon)
        // Evaluates crash flags from SafetyRecoveryManager to ensure items are unhidden on recovery
        statusItemCoordinator.setupStatusItems()
        
        // Step 5: Start background monitoring and automation engines
        activateBackgroundEngines()
        
        // Step 6: Start observing display configuration changes (resolution, Notch, external screens)
        NotificationCenter.default.addObserver(
            statusItemCoordinator,
            selector: #selector(StatusItemCoordinator.handleScreenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }
    
    // MARK: - Background Engine Activation (Function 2/5)
    /// Initializes and activates the event tap monitor, trigger engine, and global hotkeys.
    func activateBackgroundEngines() {
        // Step 1: Enable CGEventTap for mouse moves, clicks on empty spaces, and wheel scroll
        let tapStarted = eventTapMonitor.startMonitoring()
        if !tapStarted {
            LoggerService.shared.log(level: .error, category: "EventTap", message: "Failed to establish global event tap. Accessibility may be blocked.")
        }
        
        // Step 2: Start trigger listeners (App launch/quit, Battery, Wi-Fi, AirPods)
        triggerEngine.startListening()
        
        // Step 3: Register system-wide Carbon hotkeys (e.g. Cmd+Shift+Space for Quick Search, Cmd+Shift+H for Toggle)
        hotKeyManager.registerDefaultHotKeys()
        
        LoggerService.shared.log(level: .info, category: "AppDelegate", message: "Background engines activated successfully.")
    }
    
    // MARK: - Application Termination (Function 3/5)
    /// Cleans up before process termination: stops event taps, restores divider widths,
    /// and flags clean shutdown in SafetyRecoveryManager.
    func applicationWillTerminate(_ notification: Notification) {
        LoggerService.shared.log(level: .info, category: "AppDelegate", message: "Application will terminate. Cleaning up...")
        
        // Step 1: Invalidate event tap and hotkeys to release OS resources
        eventTapMonitor.stopMonitoring()
        hotKeyManager.unregisterAllHotKeys()
        triggerEngine.stopListening()
        
        // Step 2: Instantly collapse or reset all divider status items to 0 length
        // This ensures the user's menu bar icons are never permanently hidden if Furl quits
        statusItemCoordinator.collapseAllDividersInstantly()
        SafetyRecoveryManager.shared.resetAllDividers()
        
        // Step 3: Record normal clean shutdown flag in persistent storage
        SafetyRecoveryManager.shared.markNormalShutdown()
        
        LoggerService.shared.log(level: .info, category: "AppDelegate", message: "Clean shutdown complete.")
    }
    
    // MARK: - Reopen Handling (Function 4/5)
    /// Responds when the user clicks the application icon in Finder or launches via Raycast/Alfred while already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        LoggerService.shared.log(level: .debug, category: "AppDelegate", message: "Handling reopen action.")
        statusItemCoordinator.toggleHiddenZone()
        return true
    }
    
    // MARK: - URL Event Handling (Function 5/5)
    /// Dispatches incoming `furl://` URL schemes triggered from Shortcuts, browser links, or third-party apps.
    @objc func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        guard let urlString = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString) else {
            LoggerService.shared.log(level: .error, category: "Router", message: "Invalid AppleEvent URL descriptor.")
            return
        }
        
        LoggerService.shared.log(level: .info, category: "Router", message: "Received URL scheme request: \(url.absoluteString)")
        router.route(url: url)
    }
    
    // MARK: - POSIX Signal Handler Installation via DispatchSource
    private func installSignalHandlers() {
        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler {
            LoggerService.shared.log(level: .warning, category: "Signals", message: "Caught SIGTERM via DispatchSource. Executing emergency cleanup.")
            SafetyRecoveryManager.shared.resetAllDividers()
            SafetyRecoveryManager.shared.markNormalShutdown()
            NSApp.terminate(nil)
        }
        termSource.resume()
        self.sigtermSource = termSource
        
        signal(SIGHUP, SIG_IGN)
        let hupSource = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
        hupSource.setEventHandler {
            LoggerService.shared.log(level: .warning, category: "Signals", message: "Caught SIGHUP via DispatchSource. Reloading configurations.")
            AppConfiguration.shared.reloadFromDefaults()
        }
        hupSource.resume()
        self.sighupSource = hupSource
    }
}
