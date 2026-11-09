import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// Hiding NookBar's icon (HIDE-11, R11): a 0 pt item with no image that takes no click, never turned off.
@MainActor
@Suite("Icon hiding")
struct IconHidingTests {
    @Test("hidden, the icon is 0 pt long with no image and takes no click; shown, it is square with its style (R11.a)")
    func hideAndShow() {
        let button = NSButton()
        let logo = NSImage(size: NSSize(width: 18, height: 18))
        #expect(StatusItemController.applyHidden(true, to: button, style: .nookBar, logo: logo) == 0)
        #expect(button.image == nil)
        #expect(!button.isEnabled)
        #expect(
            StatusItemController.applyHidden(false, to: button, style: .nookBar, logo: logo)
                == Double(NSStatusItem.squareLength))
        #expect(button.image === logo)
        #expect(button.isEnabled)
    }

    @Test("a hidden icon's gap takes no click, left or right (R11.d)", .tags(.negative))
    func gapTakesNoClick() throws {
        let up = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
        let right = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
        #expect(StatusItemController.action(for: up, hidden: true) == nil)
        #expect(StatusItemController.action(for: right, hidden: true) == nil)
        #expect(StatusItemController.action(for: up, hidden: false) == .toggleHidden)
    }
}
