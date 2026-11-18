import Foundation
import NookBarCore
import NookBarPlatform
import Testing

/// System Settings as the permission helper reads it (R5, INV3 of SPEC-FURL-2026-11-16-001): its largest window at
/// the normal level, in AppKit's coordinates, from owners, levels and bounds alone.
@Suite("System Settings window")
struct SystemSettingsWindowTests {
    private typealias Window = SystemSettingsPanes.OwnedWindow

    @Test("the largest normal-level window of System Settings, turned from Quartz's coordinates into AppKit's")
    func mainWindow() {
        let windows = [
            // The authentication sheet, in front of the window it belongs to.
            Window(processIdentifier: 7, layer: 0, bounds: ScreenRect(x: 300, y: 120, width: 400, height: 250)),
            Window(processIdentifier: 7, layer: 0, bounds: ScreenRect(x: 100, y: 80, width: 680, height: 500)),
            Window(processIdentifier: 9, layer: 0, bounds: ScreenRect(x: 0, y: 0, width: 1920, height: 1050)),
            Window(processIdentifier: 7, layer: 25, bounds: ScreenRect(x: 0, y: 0, width: 1920, height: 30)),
        ]
        #expect(
            SystemSettingsPanes.mainWindow(of: 7, in: windows, mainDisplayHeight: 1080)
                == ScreenRect(x: 100, y: 500, width: 680, height: 500))
    }

    @Test("a window on a display above the main one gets a y above the main display's top")
    func displayAbove() {
        let windows = [
            Window(processIdentifier: 7, layer: 0, bounds: ScreenRect(x: 200, y: -900, width: 680, height: 500))
        ]
        #expect(
            SystemSettingsPanes.mainWindow(of: 7, in: windows, mainDisplayHeight: 1080)
                == ScreenRect(x: 200, y: 1480, width: 680, height: 500))
    }

    @Test("no normal-level window of System Settings with some area on screen gives none", .tags(.negative))
    func noWindow() {
        let windows = [
            Window(processIdentifier: 9, layer: 0, bounds: ScreenRect(x: 0, y: 0, width: 800, height: 600)),
            Window(processIdentifier: 7, layer: 3, bounds: ScreenRect(x: 0, y: 0, width: 800, height: 600)),
            Window(processIdentifier: 7, layer: 0, bounds: ScreenRect(x: 10, y: 10, width: 0, height: 0)),
        ]
        #expect(SystemSettingsPanes.mainWindow(of: 7, in: windows, mainDisplayHeight: 1080) == nil)
    }

    @Test("the adapter reads the window list but no window's name or picture, so it needs no Screen Recording (INV3)")
    func noNamesOrPictures() throws {
        let path = "NookBarKit/Sources/NookBarPlatform/SystemSettingsPanes.swift"
        let source = try #require(try SourceScan.files().first { $0.path == path }?.text)
        #expect(source.contains("CGWindowListCopyWindowInfo"))
        for token in [
            "kCGWindowName", "CGWindowListCreateImage", "SCShareableContent", "SCScreenshotManager", "AXUIElement",
        ] {
            #expect(!source.contains(token), "\(path) holds \(token)")
        }
    }
}
