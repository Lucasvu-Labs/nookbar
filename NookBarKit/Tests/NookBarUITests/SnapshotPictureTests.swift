import AppKit
import Foundation
import Testing

@testable import NookBarUI

/// `make snapshots` draws each window as the window server shows it when it can, and with `cacheDisplay` otherwise, and
/// says which in the picture's text (R12 of the slice 2 spec).
@Suite("Snapshot pictures")
struct SnapshotPictureTests {
    private func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 120), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.title = "Picture"
        window.isReleasedWhenClosed = false
        return window
    }

    @Test("a picture the window server gave is the PNG, and its text says so")
    func windowServer() async {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let picture = await Snapshots.picture(of: window(), text: "window: Picture") { _ in png }
        #expect(picture.png == png)
        #expect(picture.text == "picture: window server\nwindow: Picture")
    }

    @Test("without a picture from the window server, cacheDisplay draws it and the text says so", .tags(.negative))
    func fallsBack() async throws {
        let picture = await Snapshots.picture(of: window(), text: "window: Picture") { _ in nil }
        let png = try #require(picture.png)
        #expect(NSBitmapImageRep(data: png) != nil)
        #expect(picture.text == "picture: cacheDisplay\nwindow: Picture")
    }

    @Test("with no capture at all, cacheDisplay draws it", .tags(.negative))
    func noCapture() async {
        let picture = await Snapshots.picture(of: window(), text: "window: Picture", capture: nil)
        #expect(picture.png != nil)
        #expect(picture.text.hasPrefix("picture: cacheDisplay\n"))
    }
}
