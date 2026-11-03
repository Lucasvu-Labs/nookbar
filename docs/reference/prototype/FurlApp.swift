//
//  FurlApp.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: App Layer
//  Description: Application entry point for Furl. Configures NSApplication activation
//               policy as an accessory (UIElement / menu bar only) application,
//               verifies crash safety flags, and boots core coordinators.
//

import SwiftUI
import AppKit

@main
struct FurlApp: App {
    // MARK: - App Delegate Adaptor
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    // MARK: - Shared State
    @StateObject private var appConfiguration = AppConfiguration.shared
    
    // MARK: - Initializer (Function 1/2)
    /// Initializes Furl application lifecycle, verifies fail-safe flags before AppKit window server attachment,
    /// and configures the process activation policy so Furl never appears in the Dock or Cmd+Tab switcher.
    init() {
        // Step 1: Perform fast synchronous pre-flight safety check
        // If the previous launch terminated abnormally (crash/panic), reset all divider widths immediately
        SafetyRecoveryManager.shared.performStartupSanityCheck()
        
        // Step 2: Configure accessory activation policy (LSUIElement = YES equivalent at runtime)
        // This ensures the application runs quietly in the menu bar without a Dock tile.
        let policyConfigured = NSApplication.shared.setActivationPolicy(.accessory)
        if !policyConfigured {
            LoggerService.shared.log(
                level: .warning,
                category: "AppLifecycle",
                message: "Failed to explicitly set NSApplication.ActivationPolicy to .accessory. Checking Info.plist LSUIElement."
            )
        }
        
        // Step 3: Register default preference domains and fallback options
        AppConfiguration.shared.reloadFromDefaults()
        
        LoggerService.shared.log(
            level: .info,
            category: "AppLifecycle",
            message: "FurlApp initialized successfully in accessory mode."
        )
    }
    
    // MARK: - App Body (Function 2/2)
    /// Declares the SwiftUI scene graph. For an accessory status-bar utility, standard window scenes
    /// are replaced with an empty Settings scene or custom NSWindowController activations managed by AppDelegate.
    var body: some Scene {
        // Standard macOS Settings scene (Cmd+,)
        Settings {
            PreferencesRootView()
                .environmentObject(appConfiguration)
                .frame(minWidth: 640, minHeight: 480)
        }
    }
}

// MARK: - Stub for SwiftUI Settings Root View
struct PreferencesRootView: View {
    @EnvironmentObject var config: AppConfiguration
    
    var body: some View {
        TabView {
            Text("General Settings")
                .tabItem { Label("General", systemImage: "gearshape") }
            Text("Triggers & Automations")
                .tabItem { Label("Triggers", systemImage: "bolt.fill") }
            Text("Appearance & Spacing")
                .tabItem { Label("Appearance", systemImage: "paintbrush.fill") }
        }
        .padding(20)
    }
}
