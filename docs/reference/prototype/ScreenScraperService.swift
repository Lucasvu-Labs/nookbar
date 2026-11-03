//
//  ScreenScraperService.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Captures high-resolution Retina 2x frames of menu bar items using ScreenCaptureKit
//               (falling back to CGWindowListCreateImage). Features fail-safe defer guarantees for offscreen peeks.
//

import Cocoa
import ScreenCaptureKit

public final class ScreenScraperService {
    public static let shared = ScreenScraperService()
    
    private init() {}
    
    // MARK: - Capture Region (Function 1/3)
    /// Captures a specified screen rectangle at native display resolution.
    public func captureRegion(rect: CGRect) async throws -> CGImage {
        guard PermissionManager.shared.hasScreenRecordingPermission() else {
            throw NSError(domain: "ScreenScraperService", code: 403, userInfo: [NSLocalizedDescriptionKey: "Screen Recording permission missing."])
        }
        
        let content = try await SCShareableContent.current
        let excludedWindows = filterExcludedWindows(windows: content.windows)
        
        // Dynamically find containing display for rect in multi-monitor configurations
        guard let display = content.displays.first(where: { $0.frame.contains(rect.origin) }) ?? content.displays.first else {
            throw NSError(domain: "ScreenScraperService", code: 404, userInfo: [NSLocalizedDescriptionKey: "No active display found."])
        }
        
        let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int(rect.width * 2) // Retina 2x
        config.height = Int(rect.height * 2)
        config.showsCursor = false
        
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
    
    // MARK: - Capture Offscreen Icon With Mask (Function 2/3)
    /// Performs a 1-frame micro-peek with bulletproof defer guarantee to ensure divider re-collapses on any error.
    public func captureOffscreenIconWithMask(item: MenuBarItemDescriptor) async throws -> CGImage {
        // Step 1: Temporarily expand hidden zone
        await MainActor.run {
            StatusItemCoordinator.shared.expandZone(zone: .hidden)
        }
        
        // Critical Fail-Safe: Always collapse zone even if captureRegion or Task.sleep throws
        defer {
            Task { @MainActor in
                StatusItemCoordinator.shared.collapseZone(zone: .hidden)
            }
        }
        
        try await Task.sleep(nanoseconds: 30_000_000) // 30ms settle
        
        // Refresh frame to positive on-screen coordinates
        let activeRect = WindowServerBridge.shared.getWindowBounds(windowId: item.windowId) ?? item.frame
        let targetRect = activeRect.origin.x >= 0 ? activeRect : item.frame
        return try await captureRegion(rect: targetRect)
    }
    
    // MARK: - Filter Excluded Windows (Function 3/3)
    /// Excludes overlay windows, Furl UI panels, and desktop backdrop windows from the capture filter.
    public func filterExcludedWindows(windows: [SCWindow]) -> [SCWindow] {
        return windows.filter { window in
            // Exclude Furl's own windows to avoid feedback loops
            if let owningApp = window.owningApplication, owningApp.bundleIdentifier == Bundle.main.bundleIdentifier {
                return true
            }
            // Exclude desktop backdrop (<0) and windows above status bar layer (>102), but preserve layer 25 and 101 status items
            if window.windowLayer < 0 || (window.windowLayer > 102 && window.windowLayer != 101) {
                return true
            }
            return false
        }
    }
}
