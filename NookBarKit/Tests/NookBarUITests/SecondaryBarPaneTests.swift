import AppKit
import Foundation
import NookBarCore
import SwiftUI
import Testing

@testable import NookBarUI

/// What Settings › Secondary Bar and Widgets say and offer (R5, R6, R7, R10).
@MainActor
@Suite("Secondary bar pane")
struct SecondaryBarPaneTests {
    @Test("a member that cannot join a group says why, Accessibility first (R6.b)", .tags(.negative))
    func refusals() {
        #expect(OwnItemsController.Refusal.noAccessibility.text.contains("Accessibility"))
        #expect(OwnItemsController.Refusal.recording.text.contains("records"))
        #expect(OwnItemsController.Refusal.inAnotherGroup.text.contains("group"))
        #expect(OwnItemsController.Refusal.cannotPost.text.contains("macOS"))
        #expect(!OwnItemsController.Refusal.notMovable.text.isEmpty)
        #expect(OwnItemsController.Refusal.cannotPlan.text.contains("place"))
        #expect(OwnItemsController.Refusal.noAccessibility.offersSettings)
        #expect(!OwnItemsController.Refusal.inAnotherGroup.offersSettings)
    }

    @Test(
        "Spacers offer 8...80 pt continuous widths and styles, Groups offer symbols, and Widgets offer templates and 5 actions (SPEC-001 R2)"
    )
    func choices() {
        #expect(SecondaryBarPane.spacerWidths == [8, 16, 24, 32, 48, 64])
        #expect(SpacerWidth.range == 8...80)
        #expect(SpacerStyle.allCases == [.blank, .line, .dot])
        #expect(WidgetsPane.actions == [.toggleHidden, .secondaryBar, .quickSearch, .focusMode, .settings])
        #expect(
            WidgetsPane.actions.map(\.title) == [
                "Show or Hide Hidden Items", "Secondary Bar", "Quick Search", "Focus Mode", "Settings",
            ])
        #expect(WidgetsPane.symbols == Widget.symbols)
        #expect(WidgetsPane.templates == WidgetTemplate.allCases)
    }

    @Test("the add list of a group comes from the last reading that placed every zone, with the apps that run (R6.e)")
    func candidates() {
        let store = FakeOwnItemsStore()
        let own = OwnItemsController(
            store: store, makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let rig = SecondaryBarControllerTests.Rig()
        rig.noteFullReading()
        #expect(rig.controller.running == BarFixture.running)
        let keys = own.candidates(in: rig.controller.lastFullReading, running: rig.controller.running).map(\.key)
        #expect(keys == [BarFixture.key("x"), BarFixture.key("h1"), BarFixture.key("h2"), BarFixture.key("a")])
    }

    @Test("a group's member is named by its app from the last reading, or by its key when its app is not running")
    func memberNames() {
        let reading = BarFixture.reading()
        #expect(GroupRow.name(of: BarFixture.key("h1"), in: reading) == "H1")
        #expect(GroupRow.name(of: BarFixture.key("gone"), in: reading) == "com.example.gone")
        #expect(GroupRow.name(of: ItemKey(text: "com.example.stats/CPU")!, in: nil) == "com.example.stats – CPU")
    }

    @Test(
        "R3/R6: SecondaryBarPane alwaysShow binding updates controller and GroupRow.itemImage bounds Retina/appIcon to 20x20 pt"
    )
    func alwaysShowAndGroupRowItemImage() throws {
        let rig = SecondaryBarControllerTests.Rig()
        let permissions = PermissionsModel.fake()
        let own = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { FakeOwnItem($0, id: $1) }, mover: FakeMover(), showEveryZone: {})
        let appBitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let appNSImage = NSImage(size: NSSize(width: 32, height: 32))
        appNSImage.addRepresentation(appBitmap)

        let pane = SecondaryBarPane(bar: rig.controller, ownItems: own, permissions: permissions) { bundle in
            bundle == "com.example.stats" ? appNSImage : nil
        }
        #expect(!rig.controller.alwaysShow)
        pane.$bar.alwaysShow.wrappedValue = true
        #expect(rig.controller.alwaysShow)
        #expect(rig.settings.settings.secondaryBar.alwaysShow)

        // Wide Retina picture fits inside <= 20 x 20 pt preserving aspect ratio without mutating cached NSImage.
        let picRep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 160, pixelsHigh: 44, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let picPNG = try #require(picRep.representation(using: .png, properties: [:]))
        let picture = ItemPicture(
            png: picPNG, pixelWidth: 160, pixelHeight: 44, pointWidth: 80, pointScale: 2.0,
            hasTransparentBackground: true, glyphsAreLight: true)
        let statsKey = try #require(ItemKey(bundleIdentifier: "com.example.stats", name: "CPU"))

        let picImage = GroupRow.itemImage(for: statsKey, picture: picture, appIcon: pane.appIcon)
        #expect(picImage.size.width > 0 && picImage.size.width <= 20)
        #expect(picImage.size.height > 0 && picImage.size.height <= 20)
        #expect(picImage.size.width > picImage.size.height)

        // Nil picture falls back to copied appIcon bounded to 20 x 20 pt without mutating original appNSImage.
        let iconFallback = GroupRow.itemImage(for: statsKey, picture: nil, appIcon: pane.appIcon)
        #expect(iconFallback.size == NSSize(width: 20, height: 20))
        #expect(appNSImage.size == NSSize(width: 32, height: 32))

        // Neither picture nor appIcon falls back to menubar.rectangle template symbol.
        let unknownKey = BarFixture.key("unknown")
        let symbolFallback = GroupRow.itemImage(for: unknownKey, picture: nil, appIcon: pane.appIcon)
        #expect(symbolFallback.isTemplate)
    }
}
