import AppKit
import Foundation
import NookBarCore
import Testing

@testable import NookBarUI

/// Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1–R4) over the layout controller of slice 5's tests.
@MainActor
@Suite("Menu bar wells")
struct MenuBarWellsTests {
    private func key(_ name: String) -> ItemKey { FakeArrangeBar.key(name) }

    private func items(_ chips: [WellChip]) -> [String] {
        chips.map { chip in
            switch chip.kind {
            case .item(let key): key.text.replacingOccurrences(of: "com.example.", with: "")
            case .locked: "locked"
            case .newItems: "new"
            case .system: "system"
            case .spacer: "spacer"
            case .group: "group"
            case .widget: "widget"
            }
        }
    }

    @Test("the wells list each zone's items left to right, New items first in Hidden (R1.a)")
    func wells() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(items(model.chips(in: .visible)) == ["a", "b"])
        #expect(items(model.chips(in: .hidden)) == ["new", "h"])
        #expect(items(model.chips(in: .alwaysHidden)) == ["x"])
    }

    @Test("without a full reading the wells hold only New items (R1.b)", .tags(.negative))
    func noReading() {
        let rig = LayoutRig()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(items(model.chips(in: .visible)).isEmpty)
        #expect(items(model.chips(in: .hidden)) == ["new"])
    }

    @Test("a dropped in Hidden before nil places it after h, and before 0 places it first (R2.a, SPEC-5 R3)")
    func dropInHidden() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.item(key("a")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits == [.move(key("a"), to: .hidden), .right(key("a"))])
        #expect(items(model.chips(in: .hidden)) == ["new", "h", "a"])

        let firstRig = LayoutRig()
        firstRig.note()
        let firstModel = ZoneWellsModel(layout: firstRig.controller, ownItems: nil)
        #expect(firstModel.drop(WellPayload.item(key("a")), in: .hidden, before: 0))
        #expect(firstRig.controller.pendingEdits == [.move(key("a"), to: .hidden)])
        #expect(items(firstModel.chips(in: .hidden)) == ["new", "a", "h"])
    }

    @Test("b dragged in front of a queues one step left (R2.b)")
    func reorder() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.item(key("b")), in: .visible, before: 0))
        #expect(rig.controller.pendingEdits == [.left(key("b"))])
    }

    @Test("h dropped in Hidden, its own zone, queues nothing (R2.c)", .tags(.negative))
    func ownZone() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.drop(WellPayload.item(key("h")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
    }

    @Test(
        "New items dropped in Visible makes Visible the zone for new items and sits at trailing movable edge (R2.d, SPEC-003 R3)"
    )
    func newItems() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.drop(WellPayload.newItems, in: .visible, before: nil))
        #expect(rig.settings.settings.menuBar.newItemZone == .visible)
        #expect(items(model.chips(in: .visible)) == ["a", "b", "new"])
    }

    @Test("without Accessibility no item drop is taken and nothing is queued (R3.a)", .tags(.negative))
    func noAccessibility() {
        let rig = LayoutRig(accessibility: false)
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.acceptsItems)
        #expect(!model.drop(WellPayload.item(key("a")), in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
        // New items still moves: it drags nothing.
        #expect(model.drop(WellPayload.newItems, in: .alwaysHidden, before: nil))
    }

    @Test("a copy that records its drags takes no item drop", .tags(.negative))
    func recording() {
        let rig = LayoutRig(recordsDrags: true)
        // A recording copy's dragger may not post, as the app's recorder says.
        rig.dragger.canPost = false
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.acceptsItems)
    }

    @Test(
        "R1.a/U2: a spacer dropped with drag permission queues placement edits, and without permission sets spacerToPlace"
    )
    func spacer() {
        let rig = LayoutRig()
        rig.note()
        let store = FakeOwnItemsStore()
        var shown = 0
        let ownItems = OwnItemsController(
            store: store, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(),
            showEveryZone: { shown += 1 })
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)
        #expect(model.drop(WellPayload.spacer, in: .hidden, before: nil))
        #expect(store.items.spacers.map(\.width) == [16])
        #expect(!model.spacerToPlace)
        #expect(!rig.controller.pendingEdits.isEmpty)
        #expect(shown == 0)

        // U2: without Accessibility, spacer still creates without synthetic drags, shows every zone, and sets spacerToPlace.
        let noAccess = LayoutRig(accessibility: false)
        noAccess.note()
        let noAccessStore = FakeOwnItemsStore()
        var noAccessShown = 0
        let noAccessOwn = OwnItemsController(
            store: noAccessStore, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(),
            showEveryZone: { noAccessShown += 1 })
        let noAccessModel = ZoneWellsModel(layout: noAccess.controller, ownItems: noAccessOwn)
        #expect(noAccessModel.drop(WellPayload.spacer, in: .hidden, before: nil))
        #expect(noAccessStore.items.spacers.count == 1)
        #expect(noAccessModel.spacerToPlace)
        #expect(noAccess.controller.pendingEdits.isEmpty)
        #expect(noAccessShown == 1)
    }

    @Test("a spacer dropped in Always Hidden needs no ⌘-drag (R4)", .tags(.negative))
    func spacerAlwaysHidden() {
        let rig = LayoutRig()
        let store = FakeOwnItemsStore()
        let ownItems = OwnItemsController(
            store: store, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(), showEveryZone: {})
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)
        #expect(model.drop(WellPayload.spacer, in: .alwaysHidden, before: nil))
        #expect(!model.spacerToPlace)
    }

    @Test("a chip's menu moves its item as a drop would, and not without leave to drag (R8)")
    func chipMenu() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        model.move(key("a"), to: .alwaysHidden)
        model.moveLeft(key("b"))
        #expect(rig.controller.pendingEdits == [.move(key("a"), to: .alwaysHidden), .left(key("b"))])
        let refused = LayoutRig(accessibility: false)
        refused.note()
        let noAccess = ZoneWellsModel(layout: refused.controller, ownItems: nil)
        noAccess.moveRight(key("a"))
        #expect(refused.controller.pendingEdits.isEmpty)
    }

    @Test("a payload that is no item, New items or spacer is refused", .tags(.negative))
    func unknownPayload() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(!model.drop("hello", in: .hidden, before: nil))
        #expect(rig.controller.pendingEdits.isEmpty)
    }

    @Test(
        "chips keep exact bar order for spacers and system items in every zone and ChipMenu moves work across zones (SPEC-5 R3.a, R3.b)"
    )
    func interleavedChipsAndAllZoneMoves() {
        let spacerH = UUID()
        let spacerAH = UUID()
        let nookBar = "com.lucasvu-labs.nookbar"
        func scanned(_ bundle: String?, x: Double, id: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: bundle, identifier: id, frame: ScreenRect(x: x, y: 0, width: 24, height: 24)),
                appName: bundle ?? "sys")
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: nookBar, name: "NookBar"), outcome: .read
                ),
                AppScan(
                    target: ScanTarget(processIdentifier: 2, bundleIdentifier: "com.example.x1", name: "x1"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 3, bundleIdentifier: "com.example.x2", name: "x2"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 4, bundleIdentifier: "com.example.h1", name: "h1"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 5, bundleIdentifier: "com.example.h2", name: "h2"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 6, bundleIdentifier: "com.example.v1", name: "v1"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 7, bundleIdentifier: "com.example.v2", name: "v2"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(
                        processIdentifier: 8, bundleIdentifier: "com.apple.MenuBarAgent", name: "System"),
                    outcome: .read),
            ],
            items: [
                scanned("com.example.x1", x: 100),
                scanned(nookBar, x: 130, id: ItemIdentity.ownIdentifierPrefix + "spacer." + spacerAH.uuidString),
                scanned("com.example.x2", x: 160),
                scanned(nookBar, x: 200, id: ControlItem.alwaysHiddenDivider.identifier),
                scanned(nookBar, x: 224, id: ControlItem.alwaysHiddenExtension.identifier),
                scanned("com.example.h1", x: 260),
                scanned(nookBar, x: 290, id: ItemIdentity.ownIdentifierPrefix + "spacer." + spacerH.uuidString),
                scanned("com.example.h2", x: 320),
                scanned(nookBar, x: 360, id: ControlItem.hiddenDivider.identifier),
                scanned(nookBar, x: 384, id: ControlItem.hiddenExtension.identifier),
                scanned(nookBar, x: 408, id: ControlItem.icon.identifier),
                scanned("com.example.v1", x: 440),
                scanned("com.apple.MenuBarAgent", x: 470),
                scanned("com.example.v2", x: 500),
            ])
        let rig = LayoutRig()
        let reading = MenuBarReading(scan: scan, readAt: rig.time.now(), readDate: Date(), zonesShown: true)
        rig.controller.noteReading(reading, mainMenuBarOnScreen: true, decision: .record)
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(items(model.chips(in: .alwaysHidden)) == ["x1", "spacer", "x2"])
        #expect(items(model.chips(in: .hidden)) == ["new", "h1", "spacer", "h2"])
        #expect(items(model.chips(in: .visible)) == ["v1", "system", "v2"])

        model.moveLeft(key("h2"))
        model.moveRight(key("x1"))
        #expect(rig.controller.pendingEdits == [.left(key("h2")), .right(key("x1"))])
    }

    @Test("chips preserve menu bar item aspect widths and system items resolve systemPictures (SPEC-001 R3.a, R3.c)")
    func proportionalSizingAndSystemPictures() {
        let rig = LayoutRig()
        rig.note()
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        let widePic = ItemPicture(png: Data(), pixelWidth: 160, pixelHeight: 48, pointWidth: 80)
        #expect(
            WellChipLayout.size(for: widePic, chipWidth: 80, trackContentHeight: 24) == CGSize(width: 80, height: 24))
        // Notched 32 pt bar crop (180×64 px) scales proportionally to 68×24 at 24 pt height (or 56×20 at 20 pt) so
        // `.scaledToFit()` leaves no dead horizontal padding inside the chip frame.
        let notchedWide = ItemPicture(png: Data(), pixelWidth: 180, pixelHeight: 64, pointWidth: 90)
        #expect(
            WellChipLayout.size(for: notchedWide, chipWidth: 90, trackContentHeight: 24)
                == CGSize(width: 68, height: 24))
        #expect(
            WellChipLayout.size(for: notchedWide, chipWidth: 90, trackContentHeight: 20)
                == CGSize(width: 56, height: 20))
        #expect(WellChipLayout.size(for: nil, chipWidth: 80, trackContentHeight: 20) == CGSize(width: 20, height: 20))

        let sysChip = WellChip(kind: .system(1), appName: "Clock", width: 90)
        #expect(sysChip.picture(in: [:], system: [1: notchedWide]) == notchedWide)
        #expect(sysChip.picture(in: [:], system: [:]) == nil)
        _ = model
    }

    @Test("unavailableNotice prioritizes recordsDrags over cannotPost and returns nil while unsettled (SPEC-001 R4)")
    func unavailableNoticePriority() {
        let recording = LayoutRig(recordsDrags: true)
        recording.dragger.canPost = false
        recording.note()
        let recordingModel = ZoneWellsModel(layout: recording.controller, ownItems: nil)
        #expect(recordingModel.unavailableNotice == .recordsDrags)
        #expect(!recordingModel.acceptsPayload(WellPayload.item(key("a"))))
        #expect(recordingModel.acceptsPayload(WellPayload.newItems))
        #expect(recordingModel.acceptsPayload(WellPayload.spacer))
        #expect(!recordingModel.acceptsPayload("plain text"))

        var unsettledSettings = NookBarSettings.defaults
        unsettledSettings.layoutUnsettled = true
        let unsettled = LayoutRig(
            saved: Arrangement(visible: [key("a")], hidden: [key("b"), key("h")], alwaysHidden: [key("x")]),
            settings: unsettledSettings)
        unsettled.note(.hold([.recordingPaused]))
        let unsettledModel = ZoneWellsModel(layout: unsettled.controller, ownItems: nil)
        #expect(unsettled.controller.isUnsettled)
        #expect(unsettledModel.acceptsItems)
        #expect(unsettledModel.unavailableNotice == nil)
    }

    @Test(
        "SPEC-003 T2: 1:1 pointScale sizing at trackContentHeight 26, trailing Visible New items before locked tail, locked .stable chips stay visible non-draggable, and dropping past locked tail fails",
        .tags(.negative))
    func retinaScaleVisibleNewItemsOrderAndLockedTailReject() throws {
        // R2.a: trackContentHeight == 26 pt, 160x48 @ 2x preserves 80x24 pt native Retina scale, and 3x fractional
        // width/height are never rounded down below exact pixelWidth/scale (SPEC-004 R2).
        #expect(WellChipLayout.trackContentHeight == 26)
        let retinaPic = ItemPicture(png: Data(), pixelWidth: 160, pixelHeight: 48, pointWidth: 80, pointScale: 2)
        #expect(WellChipLayout.size(for: retinaPic, chipWidth: 80) == CGSize(width: 80, height: 24))
        let threeXOdd = ItemPicture(png: Data(), pixelWidth: 73, pixelHeight: 72, pointWidth: 24.3, pointScale: 3)
        let oddSize = WellChipLayout.size(for: threeXOdd, chipWidth: 25)
        #expect(abs(oddSize.width - (73.0 / 3.0)) < 0.0001)
        #expect(oddSize.height == 24)
        let previewOdd = WellChipLayout.dragPreviewSize(for: CGSize(width: 73, height: 72), pointScale: 3)
        #expect(abs(previewOdd.width - (73.0 / 3.0)) < 0.0001)
        #expect(previewOdd.height == 24)

        // R3.a + R4.a + R4.b: Visible ends with New items before trailing locked tail (.system + LockedItems .stable).
        let nookBar = "com.lucasvu-labs.nookbar"
        func scanned(_ bundle: String?, x: Double, id: String? = nil) -> ScannedItem {
            ScannedItem(
                reading: ItemReading(
                    bundleIdentifier: bundle, identifier: id, frame: ScreenRect(x: x, y: 0, width: 24, height: 33)),
                appName: bundle ?? "sys")
        }
        let scan = MenuBarScan(
            trusted: true,
            apps: [
                AppScan(
                    target: ScanTarget(processIdentifier: 1, bundleIdentifier: nookBar, name: "NookBar"), outcome: .read
                ),
                AppScan(
                    target: ScanTarget(processIdentifier: 2, bundleIdentifier: "com.example.v1", name: "v1"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 3, bundleIdentifier: "com.example.v2", name: "v2"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 4, bundleIdentifier: "com.apple.controlcenter", name: "CC"),
                    outcome: .read),
                AppScan(
                    target: ScanTarget(processIdentifier: 5, bundleIdentifier: "com.apple.MenuBarAgent", name: "Clock"),
                    outcome: .read),
            ],
            items: [
                scanned(nookBar, x: 100, id: ControlItem.alwaysHiddenDivider.identifier),
                scanned(nookBar, x: 120, id: ControlItem.alwaysHiddenExtension.identifier),
                scanned(nookBar, x: 140, id: ControlItem.hiddenDivider.identifier),
                scanned(nookBar, x: 160, id: ControlItem.hiddenExtension.identifier),
                scanned(nookBar, x: 180, id: ControlItem.icon.identifier),
                scanned("com.example.v1", x: 220),
                scanned("com.example.v2", x: 260),
                scanned("com.apple.controlcenter", x: 320, id: "com.apple.menuextra.controlcenter"),
                scanned("com.apple.MenuBarAgent", x: 360),
            ])
        let rig = LayoutRig()
        rig.controller.newItemZone = .visible
        let reading = MenuBarReading(scan: scan, readAt: rig.time.now(), readDate: Date(), zonesShown: true)
        rig.controller.noteReading(reading, mainMenuBarOnScreen: true, decision: .record)
        let ownItems = OwnItemsController(
            store: FakeOwnItemsStore(), makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: FakeMover(),
            showEveryZone: {})
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)

        let chips = model.chips(in: .visible)
        // Expected: v1, v2, new, locked CC (visible & non-draggable), system Clock (non-draggable)
        #expect(chips.count == 5)
        #expect(items(chips) == ["v1", "v2", "new", "locked", "system"])
        #expect(!chips[0].isImmovableSystemItem)
        #expect(!chips[2].isImmovableSystemItem)
        #expect(chips[3].isImmovableSystemItem)
        #expect(chips[4].isImmovableSystemItem)
        #expect(!chips[3].isDraggable)
        #expect(!chips[4].isDraggable)
        #expect(model.trailingLockedStart(in: .visible) == 3)
        #expect(model.trailingLockedStart(in: .hidden) == nil)
        let ccKey = try #require(ItemKey(text: "com.apple.controlcenter/com.apple.menuextra.controlcenter"))
        #expect(chips[3].picture(in: [ccKey: retinaPic], system: [:]) == retinaPic)

        // R4.a: dropping past start of trailing locked tail (index 3) is refused for items, New items, and Spacer.
        #expect(!model.drop(WellPayload.item(key("v1")), in: .visible, before: 4))
        #expect(!model.drop(WellPayload.newItems, in: .visible, before: 4))
        #expect(!model.drop(WellPayload.spacer, in: .visible, before: 4))
        #expect(rig.controller.pendingEdits.isEmpty)
        // `before: nil` on a locked-tail zone places before the locked tail (after v2, never after Clock).
        #expect(model.drop(WellPayload.item(key("v1")), in: .visible, before: nil))
        #expect(rig.controller.pendingEdits == [.right(key("v1"))])

        // Dropping right at index 3 (immediately before locked tail) on a fresh rig works cleanly.
        let rigAtLockedBoundary = LayoutRig()
        rigAtLockedBoundary.controller.newItemZone = .visible
        rigAtLockedBoundary.controller.noteReading(reading, mainMenuBarOnScreen: true, decision: .record)
        let boundaryModel = ZoneWellsModel(layout: rigAtLockedBoundary.controller, ownItems: nil)
        #expect(boundaryModel.drop(WellPayload.item(key("v1")), in: .visible, before: 3))
        #expect(rigAtLockedBoundary.controller.pendingEdits == [.right(key("v1"))])
    }

    @Test(
        "R1.a: palette drops of Spacer, Group and Widget insert between a and b before next scan and chips are draggable"
    )
    func paletteDropsSpacerGroupWidgetAndOwnItemDrag() throws {
        let rig = LayoutRig()
        rig.note()
        let ownStore = FakeOwnItemsStore()
        let ownItems = OwnItemsController(
            store: ownStore, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: rig.controller,
            showEveryZone: {})
        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)

        // Drop Spacer between a (index 0) and b (index 1) in Visible before any rescan.
        #expect(model.drop(WellPayload.spacer, in: .visible, before: 1))
        #expect(!model.spacerToPlace)
        let spacer = try #require(ownStore.items.spacers.first)
        #expect(spacer.width == 16)
        #expect(spacer.style == .blank)
        let spacerKey = ItemKey.ownItem(.spacer, id: spacer.id)
        #expect(rig.controller.editorArrangement?.visible == [key("a"), spacerKey, key("b")])
        #expect(items(model.chips(in: .visible)) == ["a", "spacer", "b"])
        #expect(model.chips(in: .visible)[1].isDraggable)

        // Drop Group after b (before: nil) and Widget before a (before: 0).
        #expect(model.drop(WellPayload.group, in: .visible, before: nil))
        let group = try #require(ownStore.items.groups.first)
        #expect(group.name == "Group")
        #expect(group.symbol == "square.stack")

        #expect(model.drop(WellPayload.widget, in: .visible, before: 0))
        let widget = try #require(ownStore.items.widgets.first)
        #expect(widget.symbol == "star")
        #expect(widget.action == .secondaryBar)
        #expect(items(model.chips(in: .visible)) == ["widget", "a", "spacer", "b", "group"])

        // Dragging the Group chip into Hidden queues a move edit for its ownItem key.
        let groupKey = ItemKey.ownItem(.group, id: group.id)
        #expect(model.drop(WellPayload.item(groupKey), in: .hidden, before: nil))
        #expect(items(model.chips(in: .hidden)) == ["new", "h", "group"])
    }

    @Test(
        "R3.a/R3.c/INV1: chip context menu delegates clicks, toggles Focus allowlist, assigns groups and disables forbidden items",
        .tags(.negative))
    func chipContextMenuActionsAndDisabledGuards() throws {
        let rig = LayoutRig()
        rig.note()
        let profiles = ProfilesController(
            layout: rig.controller, settings: rig.settings, files: FakeProfileFiles())
        let groupID = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let widgetID = UUID(uuidString: "00000000-0000-0000-0000-000000000088")!
        let ownStore = FakeOwnItemsStore(
            OwnItems(
                groups: [ItemGroup(id: groupID, name: "Work")],
                widgets: [Widget(id: widgetID, symbol: "bolt", badge: "Go", action: .quickSearch)]))
        var widgetActions: [WidgetAction] = []
        let ownItems = OwnItemsController(
            store: ownStore, makeItem: { kind, id in FakeOwnItem(kind, id: id) }, mover: rig.controller,
            showEveryZone: {})
        ownItems.onWidgetClick = { action, _ in widgetActions.append(action) }

        let model = ZoneWellsModel(layout: rig.controller, ownItems: ownItems)
        model.profiles = profiles
        model.runningApps = { ["com.example.a", "com.example.b", "com.example.h", "com.example.x"] }
        var clicked: [(BarMember, ClickButton)] = []
        var openedSections: [SettingsSection] = []
        model.clickItem = { member, button in clicked.append((member, button)) }
        model.openSection = { openedSections.append($0) }

        let visibleChips = model.chips(in: .visible)
        let aChip = try #require(visibleChips.first { $0.arrangementKey == key("a") })
        let menu = try #require(model.makeContextMenu(for: aChip, in: .visible, chips: visibleChips))

        let clickLeft = try #require(menu.items.first { $0.title == "Click in Menu Bar" })
        #expect(clickLeft.isEnabled)
        _ = clickLeft.target?.perform(clickLeft.action, with: clickLeft)
        #expect(clicked.count == 1)
        #expect(clicked.first?.0.key == key("a"))
        #expect(clicked.first?.1 == .left)

        let keepFocus = try #require(menu.items.first { $0.title == "Keep Visible in Focus Mode" })
        #expect(keepFocus.isEnabled)
        #expect(keepFocus.state == .off)
        _ = keepFocus.target?.perform(keepFocus.action, with: keepFocus)
        #expect(rig.controller.profiles?.active?.focusAllowlist == [key("a")])

        let groupMenu = try #require(menu.items.first { $0.title == "Group" }?.submenu)
        let workItem = try #require(groupMenu.items.first { $0.title == "Work" })
        #expect(workItem.isEnabled)
        _ = workItem.target?.perform(workItem.action, with: workItem)
        #expect(ownStore.items.groups.first?.members.map(\.key) == [key("a")])

        let shortcutItem = try #require(menu.items.first { $0.title == "Shortcut…" })
        _ = shortcutItem.target?.perform(shortcutItem.action, with: shortcutItem)
        #expect(openedSections == [.shortcuts])

        // Widget chip context menu runs widget action without synthetic clicks.
        let widgetChip = WellChip(kind: .widget(widgetID), appName: "NookBar", itemName: "Go", symbol: "bolt")
        let widgetMenu = try #require(model.makeContextMenu(for: widgetChip, in: .visible, chips: [widgetChip]))
        let runItem = try #require(widgetMenu.items.first { $0.title == "Run Widget" })
        _ = runItem.target?.perform(runItem.action, with: runItem)
        #expect(widgetActions == [.quickSearch])
        #expect(clicked.count == 1)

        // R3.c (neg): when canDrag == false or profile is locked, delegated clicks, moves, group assignment, and
        // non-empty group deletion are disabled.
        rig.dragger.canPost = false
        profiles.setLocked(LayoutRig.everydayID, true)
        let lockedMenu = try #require(model.makeContextMenu(for: aChip, in: .visible, chips: visibleChips))
        #expect(lockedMenu.items.first { $0.title == "Click in Menu Bar" }?.isEnabled == false)
        #expect(lockedMenu.items.first { $0.title == "Right-Click in Menu Bar" }?.isEnabled == false)
        #expect(lockedMenu.items.first { $0.title == "Keep Visible in Focus Mode" }?.isEnabled == false)
        #expect(lockedMenu.items.first { $0.title == "Move Right" }?.isEnabled == false)
        #expect(
            lockedMenu.items.first { $0.title == "Group" }?.submenu?.items.first { $0.title == "Work" }?.isEnabled
                == false)

        let groupChip = WellChip(kind: .group(groupID), appName: "NookBar", itemName: "Work", symbol: "square.stack")
        let lockedGroupMenu = try #require(model.makeContextMenu(for: groupChip, in: .visible, chips: [groupChip]))
        #expect(lockedGroupMenu.items.first { $0.title == "Delete" }?.isEnabled == false)
    }
}

@Suite("Well drop target")
struct WellDropTargetTests {
    @Test("insertion resolves intra-row, multi-row trailing space and end-of-zone slots (SPEC-001 R5.a)")
    func insertionSlots() {
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 20, y: 12), in: []) == nil)

        // Two rows: row 0 = indices 0, 1, 2 (y 10..34); row 1 = indices 3, 4 (y 40..64).
        let slots = [
            WellChipSlot(index: 0, frame: ScreenRect(x: 10, y: 10, width: 30, height: 24)),
            WellChipSlot(index: 1, frame: ScreenRect(x: 46, y: 10, width: 60, height: 24)),
            WellChipSlot(index: 2, frame: ScreenRect(x: 112, y: 10, width: 30, height: 24)),
            WellChipSlot(index: 3, frame: ScreenRect(x: 10, y: 40, width: 30, height: 24)),
            WellChipSlot(index: 4, frame: ScreenRect(x: 46, y: 40, width: 40, height: 24)),
        ]

        // Left half of index 1 -> beforeIndex: 1.
        let beforeOne = WellDropTarget.insertion(at: ScreenPoint(x: 60, y: 20), in: slots)
        #expect(beforeOne?.beforeIndex == 1)

        // Trailing space at end of row 0 -> beforeIndex: 3 (start of row 1), NOT nil.
        let endOfRow0 = WellDropTarget.insertion(at: ScreenPoint(x: 200, y: 20), in: slots)
        #expect(endOfRow0?.beforeIndex == 3)

        // Empty-of-movable strip ending with trailing locked tail permits dropping to its left, blocks inside/right of tail (SPEC-003 R4.a).
        let lockedTailSlots = [
            WellChipSlot(index: 0, frame: ScreenRect(x: 20, y: 10, width: 32, height: 24)),
            WellChipSlot(index: 1, frame: ScreenRect(x: 58, y: 10, width: 46, height: 24)),
            WellChipSlot(index: 2, frame: ScreenRect(x: 110, y: 10, width: 22, height: 24)),
            WellChipSlot(index: 3, frame: ScreenRect(x: 138, y: 10, width: 88, height: 24)),
        ]
        #expect(!WellDropTarget.isOverLockedTail(at: ScreenPoint(x: 108, y: 20), in: lockedTailSlots, lockedFrom: 2))
        #expect(WellDropTarget.isOverLockedTail(at: ScreenPoint(x: 110, y: 20), in: lockedTailSlots, lockedFrom: 2))
        #expect(WellDropTarget.isOverLockedTail(at: ScreenPoint(x: 240, y: 20), in: lockedTailSlots, lockedFrom: 2))

        // Left of locked tail resolves inside movable prefix or caps at lockedFrom (2), never 3 or nil.
        #expect(
            WellDropTarget.insertion(at: ScreenPoint(x: 106, y: 20), in: lockedTailSlots, lockedFrom: 2)?.beforeIndex
                == 2)
        // Inside or after locked tail returns nil (forbidden).
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 112, y: 20), in: lockedTailSlots, lockedFrom: 2) == nil)
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 230, y: 20), in: lockedTailSlots, lockedFrom: 2) == nil)

        // When Visible has ONLY trailing locked items (lockedFrom == 0), dropping left of locked tail inserts at 0.
        let lockedOnlySlots = [
            WellChipSlot(index: 0, frame: ScreenRect(x: 280, y: 10, width: 24, height: 24)),
            WellChipSlot(index: 1, frame: ScreenRect(x: 310, y: 10, width: 88, height: 24)),
        ]
        #expect(
            WellDropTarget.insertion(at: ScreenPoint(x: 120, y: 20), in: lockedOnlySlots, lockedFrom: 0)?.beforeIndex
                == 0)
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 285, y: 20), in: lockedOnlySlots, lockedFrom: 0) == nil)
    }

    @Test("ZoneWellTheme adapts strip backdrop polarity to transparent glyph brightness (SPEC-001 R3.b)")
    func themeBackdropPolarity() {
        let darkGlyph = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: false)
        #expect(!ZoneWellTheme.isDarkBackdrop(pictures: [darkGlyph], darkAppearance: true))
        #expect(!ZoneWellTheme.isDarkBackdrop(pictures: [darkGlyph], darkAppearance: false))

        let lightGlyph = ItemPicture(
            png: Data(), pixelWidth: 44, pixelHeight: 48, pointWidth: 22, hasTransparentBackground: true,
            glyphsAreLight: true)
        #expect(ZoneWellTheme.isDarkBackdrop(pictures: [lightGlyph], darkAppearance: false))
        #expect(ZoneWellTheme.isDarkBackdrop(pictures: [], darkAppearance: false))
    }

    @Test("WellDragSession rejects external drops lacking the internal drag type (SPEC-001 R5.b)", .tags(.negative))
    @MainActor
    func dragSessionRequiresInternalType() {
        #expect(WellPayload.dragTypeIdentifier == "public.utf8-plain-text")
        let session = WellDragSession()
        session.begin(WellPayload.newItems)
        #expect(session.consume(hasInternalType: false) == nil)
        #expect(session.consume(hasInternalType: true) == WellPayload.newItems)
        #expect(session.activePayload == nil)
    }

    @Test("single-row horizontal strips resolve scrolled insertion slots beyond viewport (SPEC-001 U3, R5)")
    func horizontalScrollSingleRowInsertionSlots() throws {
        // Chips arranged along a single horizontal row (as in ScrollView(.horizontal) -> HStack), extending past a
        // 480 pt viewport width when scrolled slightly left (index 0 at minX = -40).
        let slots = [
            WellChipSlot(index: 0, frame: ScreenRect(x: -40, y: 9, width: 70, height: 20)),
            WellChipSlot(index: 1, frame: ScreenRect(x: 36, y: 9, width: 88, height: 20)),
            WellChipSlot(index: 2, frame: ScreenRect(x: 130, y: 9, width: 52, height: 20)),
            WellChipSlot(index: 3, frame: ScreenRect(x: 188, y: 9, width: 360, height: 20)),
        ]
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 45, y: 18), in: slots)?.beforeIndex == 1)
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 220, y: 18), in: slots)?.beforeIndex == 3)
        #expect(WellDropTarget.insertion(at: ScreenPoint(x: 560, y: 18), in: slots)?.beforeIndex == nil)
    }

    @Test("ZoneWellsModel splits staticUnavailableNotice from transientNotice and cancels arrangement (SPEC-002 R1.a)")
    @MainActor
    func staticAndTransientNoticesAndCancel() async {
        // Static locks stay in staticUnavailableNotice with nil transientNotice.
        let recRig = LayoutRig(recordsDrags: true)
        recRig.dragger.canPost = false
        recRig.note()
        let recModel = ZoneWellsModel(layout: recRig.controller, ownItems: nil)
        #expect(recModel.staticUnavailableNotice == .recordsDrags)
        #expect(recModel.transientNotice == nil)
        #expect(recModel.unavailableNotice == .recordsDrags)

        // Running notice populates transientNotice (for bottom bar) without shifting top staticUnavailableNotice.
        let gateRig = LayoutRig()
        gateRig.dragger.holds = true
        gateRig.note()
        let gateModel = ZoneWellsModel(layout: gateRig.controller, ownItems: nil)
        gateRig.controller.move(FakeArrangeBar.key("a"), to: .hidden)
        let deadline = Date().addingTimeInterval(3)
        while !gateRig.dragger.waiting, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(gateRig.dragger.waiting)
        #expect(gateModel.staticUnavailableNotice == nil)
        if case .running = gateModel.transientNotice {
        } else {
            Issue.record("Expected transient .running notice, got \(String(describing: gateModel.transientNotice))")
        }
        #expect(gateModel.unavailableNotice == gateModel.transientNotice)
        gateModel.cancelArrangement()
        gateRig.dragger.holds = false
        gateRig.dragger.resume()
        let settled = await gateRig.settle()
        #expect(settled)
    }

    @Test(
        "WellPictureImageCache reuses the same NSImage instance for identical PNG data and caps at 64 entries (SPEC-002 R1.b)",
        .tags(.negative))
    @MainActor
    func pictureImageCacheReusesAndCaps() throws {
        func samplePNG(byte: UInt8) throws -> Data {
            let rep = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            if let bitmap = rep.bitmapData {
                bitmap[0] = byte
                bitmap[1] = 0x80
                bitmap[2] = 0x40
                bitmap[3] = 0xff
            }
            return try #require(rep.representation(using: .png, properties: [:]))
        }

        let cache = WellPictureImageCache(limit: 64)
        let pngA = try samplePNG(byte: 1)
        let first = try #require(cache.image(for: pngA))
        let second = try #require(cache.image(for: pngA))
        #expect(first === second)

        for value in 2...70 {
            let data = try samplePNG(byte: UInt8(value))
            _ = try #require(cache.image(for: data))
        }
        #expect(cache.count <= 64)
    }

    @Test(
        "WellDragSourceView clears session, restricts mask outside app, writes internal pasteboard, hits 28x24 and forwards scrollWheel (SPEC-002 R1.a, R1.b, R1.c)",
        .tags(.negative))
    @MainActor
    func dragSourceLifecyclePasteboardAndScrollThrough() throws {
        final class RecordingScrollParent: NSView {
            var scrollCount = 0
            var rightMouseCount = 0
            var controlClickCount = 0
            override func scrollWheel(with event: NSEvent) {
                scrollCount += 1
            }
            override func rightMouseDown(with event: NSEvent) {
                rightMouseCount += 1
            }
            override func mouseDown(with event: NSEvent) {
                if event.modifierFlags.contains(.control) {
                    controlClickCount += 1
                }
            }
        }

        let parent = RecordingScrollParent(frame: NSRect(x: 0, y: 0, width: 120, height: 40))
        let session = WellDragSession()
        let dragView = WellDragSourceView(frame: NSRect(x: 10, y: 8, width: 28, height: 24))
        dragView.payload = WellPayload.newItems
        dragView.isEnabled = true
        dragView.session = session
        dragView.toolTip = "Clock"
        parent.addSubview(dragView)

        #expect(dragView.toolTip == "Clock")

        // Internal vs external operation mask + session cleanup.
        #expect(WellDragSourceView.dragThreshold == 2.5)
        #expect(WellDragSourceView.operationMask(for: .withinApplication) == [.move, .copy])
        #expect(WellDragSourceView.operationMask(for: .outsideApplication).isEmpty)

        session.begin(WellPayload.newItems)
        dragView.finishDragSession()
        #expect(session.activePayload == nil)
        #expect(session.consume(hasInternalType: false) == nil)

        // Pasteboard representation compatible with WellDropDelegate.
        let pboardItem = WellDragSourceView.makePasteboardItem(for: WellPayload.newItems)
        #expect(
            pboardItem.string(forType: NSPasteboard.PasteboardType(WellPayload.dragTypeIdentifier))
                == WellPayload.newItems)

        // Hit test stays inside its 28x24 frame and returns nil outside; scrollWheel and context clicks forward up.
        #expect(dragView.hitTest(NSPoint(x: 24, y: 20)) === dragView)
        #expect(dragView.hitTest(NSPoint(x: 50, y: 20)) == nil)
        let cgScroll = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 8, wheel2: 0, wheel3: 0))
        let scrollEvent = try #require(NSEvent(cgEvent: cgScroll))
        dragView.scrollWheel(with: scrollEvent)
        #expect(parent.scrollCount == 1)

        let rightEvent = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: NSPoint(x: 20, y: 18), modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        dragView.rightMouseDown(with: rightEvent)
        #expect(parent.rightMouseCount == 1)

        let ctrlEvent = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: NSPoint(x: 20, y: 18), modifierFlags: [.control], timestamp: 0,
                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        dragView.mouseDown(with: ctrlEvent)
        #expect(parent.controlClickCount == 1)
    }

    @Test(
        "locked-profile switch exposes transientNotice and cancelArrangement while staticUnavailableNotice stays locked (review F1)",
        .tags(.negative))
    @MainActor
    func lockedProfileSwitchKeepsTransientProgressVisible() async {
        let rig = LayoutRig(profiles: ProfileSample.set(work: ProfileSample.allAlwaysHidden, everydayLocked: true))
        rig.dragger.holds = true
        rig.note(.record)
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(rig.controller.requestProfile(ProfileSample.workID, source: .settings) == .accepted)
        let deadline = Date().addingTimeInterval(3)
        while !rig.dragger.waiting, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(rig.dragger.waiting)
        #expect(model.staticUnavailableNotice == .locked("Everyday"))
        #expect(model.unavailableNotice == .locked("Everyday"))
        if case .switching(let to, _, _) = model.transientNotice {
            #expect(to == "Work")
        } else {
            Issue.record(
                "Expected transient .switching notice while locked, got \(String(describing: model.transientNotice))")
        }
        model.cancelArrangement()
        rig.dragger.holds = false
        rig.dragger.resume()
        let settled = await rig.settle()
        #expect(settled)
        #expect(rig.controller.lastArrangement?.result == .failed(.cancelled, drags: 1))
    }

    @Test(
        "WellChipLayout.dragPreviewSize scales oversized 2x PNG or 32pt app icons and keeps 1:1 pointScale (SPEC-003 R2.a, R2.b)"
    )
    func dragPreviewSizeScalesAndClamps() {
        #expect(
            WellChipLayout.dragPreviewSize(for: CGSize(width: 44, height: 40))
                == CGSize(width: 29, height: WellChipLayout.trackContentHeight))
        #expect(
            WellChipLayout.dragPreviewSize(for: CGSize(width: 32, height: 32))
                == CGSize(width: 26, height: WellChipLayout.trackContentHeight))
        #expect(
            WellChipLayout.dragPreviewSize(for: CGSize(width: 160, height: 48), pointScale: 2)
                == CGSize(width: 80, height: 24))
        #expect(
            WellChipLayout.dragPreviewSize(for: CGSize(width: 10, height: 40))
                == CGSize(width: WellChipLayout.minimumChipWidth, height: WellChipLayout.trackContentHeight))
        #expect(
            WellChipLayout.dragPreviewSize(for: CGSize(width: 1200, height: 40))
                == CGSize(width: WellChipLayout.maximumChipWidth, height: WellChipLayout.trackContentHeight))
        #expect(
            WellChipLayout.dragPreviewSize(for: .zero)
                == CGSize(width: WellChipLayout.fallbackSquare, height: WellChipLayout.trackContentHeight))
    }

    @Test(
        "ZoneWellsModel blocks drops and shows zonesProblem on unrepairable zone issues while exposing Fix Order for outOfOrder (SPEC-004 R4.a, R4.b)",
        .tags(.negative))
    @MainActor
    func zoneProblemBlockingAndRepairAction() {
        let missingRig = LayoutRig()
        missingRig.zones.canArrange = false
        missingRig.zones.isOutOfOrder = false
        missingRig.note(.record)
        let missingModel = ZoneWellsModel(layout: missingRig.controller, ownItems: nil)
        #expect(!missingModel.acceptsItems)
        #expect(missingModel.staticUnavailableNotice == .zonesProblem)
        #expect(!missingModel.showsRepairAction)
        #expect(!missingModel.drop(WellPayload.item(FakeArrangeBar.key("a")), in: .hidden, before: 0))

        // Higher-priority blockers keep precedence over zonesProblem.
        let recRig = LayoutRig(recordsDrags: true)
        recRig.dragger.canPost = false
        recRig.zones.canArrange = false
        recRig.zones.isOutOfOrder = true
        recRig.note()
        let recModel = ZoneWellsModel(layout: recRig.controller, ownItems: nil)
        #expect(!recModel.acceptsItems)
        #expect(recModel.staticUnavailableNotice == .recordsDrags)
        #expect(!recModel.showsRepairAction)

        // When outOfOrder AND canDrag == true, items stay draggable and showsRepairAction enables the inline Fix Order banner.
        let brokenBar = FakeArrangeBar([
            .own(.alwaysHiddenDivider), .own(.alwaysHiddenExtension), .item("h"),
            .own(.hiddenDivider), .item("redcup"), .own(.hiddenExtension), .item("pen"),
            .own(.icon), .item("a"),
        ])
        let repairRig = LayoutRig(bar: brokenBar)
        repairRig.zones.reflectsBarOrder = true
        repairRig.note(.record)
        let repairModel = ZoneWellsModel(layout: repairRig.controller, ownItems: nil)
        #expect(repairModel.acceptsItems)
        #expect(repairModel.staticUnavailableNotice == nil)
        #expect(repairModel.unavailableNotice == nil)
        #expect(repairModel.showsRepairAction)
    }
}

@MainActor
@Suite("Zone cards")
struct ZoneCardTests {
    @Test("R7: a zone card counts menu bar items only, never NookBar's spacers, groups, widgets or New items")
    func cardsCountMenuBarItemsOnly() throws {
        let key = try #require(ItemKey(bundleIdentifier: "com.example.a", name: "a"))
        let counted: [WellChip.Kind] = [.item(key), .locked(key), .system(3)]
        let ignored: [WellChip.Kind] = [.spacer(UUID()), .group(UUID()), .widget(UUID()), .newItems]
        for kind in counted {
            #expect(WellChip(kind: kind, appName: "A", itemName: "a").isMenuBarItem)
        }
        for kind in ignored {
            #expect(!WellChip(kind: kind, appName: "A", itemName: "a").isMenuBarItem)
        }
    }

    @Test("R7: the Visible card names the profile in use, with its lock")
    func visibleCardNamesTheProfileInUse() {
        let rig = LayoutRig(profiles: ProfileSample.set(work: Arrangement(visible: []), everydayLocked: true))
        let model = ZoneWellsModel(layout: rig.controller, ownItems: nil)
        #expect(model.activeProfile?.name == "Everyday")
        #expect(model.activeProfile?.locked == true)
    }

    @Test(
        "r3-c2-c3-app-display-accommodations-1: a drop strip's edge or track stands at 3:1 or more against the card in either appearance, 4.5:1 with Increase Contrast"
    )
    func stripEdgesStandOutFromTheCard() throws {
        for darkAppearance in [false, true] {
            var window: StyleColor?
            NSAppearance(named: darkAppearance ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                if let color = NSColor.windowBackgroundColor.usingColorSpace(.sRGB) {
                    window = StyleColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
                }
            }
            // The card: the primary colour at 3 % over the window.
            let ink = darkAppearance ? 1.0 : 0.0
            let card = StyleColor(red: ink, green: ink, blue: ink, alpha: 0.03).composited(over: try #require(window))
            for darkTrack in [false, true] {
                for increased in [false, true] {
                    let tracks = WellStripColors.track(dark: darkTrack, targeted: false).map {
                        $0.composited(over: card)
                    }
                    let edges = WellStripColors.edge(dark: darkTrack, increasedContrast: increased)
                    #expect(tracks.count == 2 && edges.count == 2)
                    for (track, edge) in zip(tracks, edges) {
                        let boundary = max(
                            edge.composited(over: track).contrast(with: card), track.contrast(with: card))
                        #expect(
                            boundary >= (increased ? 4.5 : 3),
                            "dark appearance \(darkAppearance), dark track \(darkTrack), increased \(increased)")
                    }
                }
            }
        }
        #expect(WellStripColors.edgeWidth(targeted: false, increasedContrast: true) >= 1.5)
    }
}
