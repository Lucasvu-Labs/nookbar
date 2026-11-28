import AppKit
import NookBarCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Menu Bar's zones (`SPEC-NOOKBAR-2026-11-26-001` R3, `ADR-FURL-2026-11-26-001`): top `Live Bar Stage`
/// (`Visible` with integrated profile badge and `+ Add` palette popover) above side-by-side Bento pockets (`Nook Pocket`
/// for `Hidden` and `Vault` for `Always Hidden`), rendered on Studio Neutral Slate strips at `1:1` Retina scale.
struct ZoneWellsView: View {
    @Bindable var model: ZoneWellsModel
    /// The Add palette's popover shows (ADR-FURL-2026-11-26-001). View state: only the Add button and its popover read
    /// it, and no snapshot draws the popover, which is a window of its own (fx-52).
    @State private var paletteShown = false
    let pictures: [ItemKey: ItemPicture]
    var systemPictures: [Int: ItemPicture] = [:]
    let appIcon: (String) -> NSImage?
    var openProfiles: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var darkTrack: Bool {
        ZoneWellTheme.isDarkBackdrop(
            pictures: Array(pictures.values) + Array(systemPictures.values),
            darkAppearance: colorScheme == .dark)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let notice = model.staticUnavailableNotice {
                noticeBanner {
                    Label(notice.text, systemImage: notice.symbol)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if model.showsRepairAction {
                noticeBanner {
                    HStack(spacing: 10) {
                        Label(LayoutController.Notice.zonesProblem.text, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(String(localized: "Fix Order", bundle: .module)) {
                            model.repairControls()
                        }
                    }
                }
            }

            // The Visible strip on top, with the profile in use and the Add palette (ADR-FURL-2026-11-26-001). Zones keep
            // the app's names everywhere; the Studio names are captions (R7 of SPEC-FURL-2026-11-28-001).
            bentoStageCard {
                HStack(spacing: 8) {
                    Label(Zone.visible.title, systemImage: Zone.visible.wellSymbol)
                        .font(.headline)
                    Text(Zone.visible.studioCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let openProfiles {
                        Button(action: openProfiles) {
                            HStack(spacing: 4) {
                                Image(systemName: model.activeProfile?.symbol ?? "rectangle.stack")
                                    .font(.caption)
                                    .accessibilityHidden(true)
                                Text(
                                    model.activeProfile?.name
                                        ?? String(localized: "Profiles…", bundle: .module)
                                )
                                .font(.caption.weight(.semibold))
                                if model.activeProfile?.locked == true {
                                    Label(String(localized: "Locked", bundle: .module), systemImage: "lock.fill")
                                        .font(.caption2)
                                }
                            }
                            // Primary text on the accent's tint reads at 4.5:1 in both appearances (R11).
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        paletteShown.toggle()
                    } label: {
                        Label(String(localized: "Add", bundle: .module), systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.accentColor))
                    }
                    .buttonStyle(.plain)
                    // Opens upward, away from the Visible strip it fills (R7).
                    .popover(isPresented: $paletteShown, arrowEdge: .top) {
                        WellPalette(model: model)
                            .padding(12)
                    }
                }
                ZoneWell(
                    model: model, zone: .visible, pictures: pictures, systemPictures: systemPictures,
                    appIcon: appIcon, darkTrack: darkTrack)
            }

            // Hidden and Always Hidden side by side.
            HStack(alignment: .top, spacing: 12) {
                ForEach(Zone.pocketOrder, id: \.self) { zone in
                    let count = model.chips(in: zone).filter(\.isMenuBarItem).count
                    bentoStageCard {
                        HStack(spacing: 6) {
                            Label(zone.title, systemImage: zone.wellSymbol)
                                .font(.subheadline.weight(.semibold))
                            Text(zone.studioCaption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(verbatim: "\(count)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                                .accessibilityLabel(Text("\(count) menu bar items", bundle: .module))
                        }
                        ZoneWell(
                            model: model, zone: zone, pictures: pictures, systemPictures: systemPictures,
                            appIcon: appIcon, darkTrack: darkTrack)
                    }
                }
            }

            if model.spacerToPlace {
                noticeBanner {
                    Label(
                        String(
                            localized:
                                "macOS put the new spacer at the left end of the menu bar. ⌘-drag it to where you want it; every zone shows for now.",
                            bundle: .module),
                        systemImage: "info.circle"
                    )
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let notice = model.transientNotice {
                noticeBanner {
                    HStack(spacing: 10) {
                        Label(notice.text, systemImage: notice.symbol)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(String(localized: "Stop", bundle: .module)) {
                            model.cancelArrangement()
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func bentoStageCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private func noticeBanner<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
    }
}

extension Zone {
    /// The wells' order in Settings, as a user reads the menu bar from what shows to what hides most.
    static let wellOrder: [Zone] = [.visible, .hidden, .alwaysHidden]
    /// The two cards under the Visible strip (ADR-FURL-2026-11-26-001).
    static let pocketOrder: [Zone] = [.hidden, .alwaysHidden]

    /// The Studio name a zone's card shows as its caption, under the zone's own name (R7 of SPEC-FURL-2026-11-28-001).
    var studioCaption: String {
        switch self {
        case .visible: String(localized: "Live Bar", bundle: .module)
        case .hidden: String(localized: "Nook Pocket", bundle: .module)
        case .alwaysHidden: String(localized: "Vault", bundle: .module)
        }
    }

    var wellSymbol: String {
        switch self {
        case .visible: "eye"
        case .hidden: "eye.slash"
        case .alwaysHidden: "eye.trianglebadge.exclamationmark"
        }
    }
}

private enum WellDragSpace {
    static func name(for zone: Zone) -> String {
        "nookbar.well.\(zone.rawValue)"
    }
}

private struct WellSlotPreferenceKey: PreferenceKey {
    static let defaultValue: [WellChipSlot] = []

    static func reduce(value: inout [WellChipSlot], nextValue: () -> [WellChipSlot]) {
        value.append(contentsOf: nextValue())
    }
}

@MainActor
private final class WellSlotCache {
    var slots: [WellChipSlot] = []
}

private enum WellStripStyle {
    static let height: CGFloat = 46
    static let cornerRadius: CGFloat = 12
    static let chipSpacing: CGFloat = 8

    static func trackFill(darkTrack: Bool, targeted: Bool) -> LinearGradient {
        LinearGradient(
            colors: WellStripColors.track(dark: darkTrack, targeted: targeted).map { Color(nsColor: $0.nsColor) },
            startPoint: .top,
            endPoint: .bottom)
    }

    static func trackBorder(darkTrack: Bool, targeted: Bool, increasedContrast: Bool) -> LinearGradient {
        if targeted {
            return LinearGradient(
                colors: [Color.accentColor, Color.accentColor],
                startPoint: .top,
                endPoint: .bottom)
        }
        return LinearGradient(
            colors: WellStripColors.edge(dark: darkTrack, increasedContrast: increasedContrast).map {
                Color(nsColor: $0.nsColor)
            },
            startPoint: .top,
            endPoint: .bottom)
    }
}

/// One zone's horizontal bar strip: shows items in single-row proportional scale (trailing-aligned in Visible) or
/// "Drag items here" when empty.
struct ZoneWell: View {
    let model: ZoneWellsModel
    let zone: Zone
    let pictures: [ItemKey: ItemPicture]
    var systemPictures: [Int: ItemPicture] = [:]
    let appIcon: (String) -> NSImage?
    let darkTrack: Bool

    @State private var targeted = false
    @State private var insertion: WellInsertion?
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var slotCache = WellSlotCache()
    @State private var trackWidth: CGFloat = 0

    var body: some View {
        let chips = model.chips(in: zone)
        let space = WellDragSpace.name(for: zone)
        let isTrailingZone = zone == .visible
        ZStack(alignment: isTrailingZone ? .trailing : .leading) {
            RoundedRectangle(cornerRadius: WellStripStyle.cornerRadius, style: .continuous)
                .fill(WellStripStyle.trackFill(darkTrack: darkTrack, targeted: targeted))
            RoundedRectangle(cornerRadius: WellStripStyle.cornerRadius, style: .continuous)
                .strokeBorder(
                    WellStripStyle.trackBorder(
                        darkTrack: darkTrack, targeted: targeted, increasedContrast: contrast == .increased),
                    lineWidth: WellStripColors.edgeWidth(targeted: targeted, increasedContrast: contrast == .increased))
            if chips.isEmpty {
                Text("Drag items here", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(darkTrack ? Color.white.opacity(0.75) : Color.black.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: WellStripStyle.height)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    let lockedTailStart = model.trailingLockedStart(in: zone)
                    HStack(spacing: WellStripStyle.chipSpacing) {
                        ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                            let picture = chip.picture(in: pictures, system: systemPictures)
                            let itemIcon = icon(of: chip)
                            ChipView(
                                chip: chip, picture: picture, appIcon: itemIcon, darkTrack: darkTrack
                            )
                            .opacity(chipOpacity(for: chip, picture: picture))
                            .background(
                                GeometryReader { proxy in
                                    let frame = proxy.frame(in: .named(space))
                                    Color.clear.preference(
                                        key: WellSlotPreferenceKey.self,
                                        value: [
                                            WellChipSlot(
                                                index: index,
                                                frame: ScreenRect(
                                                    x: Double(frame.minX), y: Double(frame.minY),
                                                    width: Double(frame.width), height: Double(frame.height)))
                                        ])
                                }
                            )
                            .padding(.leading, lockedTailStart == index && index > 0 ? 4 : 0)
                            .modifier(
                                ChipDrag(
                                    payload: payload(of: chip),
                                    enabled: chip.kind == .newItems || (chip.isDraggable && model.acceptsItems),
                                    session: model.dragSession,
                                    toolTip: chip.helpText,
                                    previewPointScale: picture?.pointScale,
                                    previewImage: {
                                        if let picture, let image = WellPictureImageCache.shared.image(for: picture.png)
                                        {
                                            return image
                                        }
                                        return itemIcon
                                    })
                            )
                            .contextMenu {
                                if chip.arrangementKey != nil {
                                    ChipMenu(model: model, chip: chip, zone: zone, chips: chips)
                                }
                            }
                        }
                    }
                    .animation(.snappy(duration: 0.16), value: chips.map(\.id))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(
                        minWidth: trackWidth > 0 ? trackWidth : nil,
                        minHeight: WellStripStyle.height,
                        alignment: isTrailingZone ? .trailing : .leading)
                }
                .defaultScrollAnchor(isTrailingZone ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: isTrailingZone ? .trailing : .leading)
            }
            if targeted, let insertion {
                let caretHeight = max(insertion.caretHeight, WellChipLayout.trackContentHeight)
                Capsule()
                    .fill(Color.accentColor)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 0.75))
                    .frame(width: 3, height: caretHeight)
                    .position(x: insertion.caretX, y: insertion.caretMinY + caretHeight / 2)
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            trackWidth = $0
        }
        .clipShape(RoundedRectangle(cornerRadius: WellStripStyle.cornerRadius, style: .continuous))
        .coordinateSpace(name: space)
        .onPreferenceChange(WellSlotPreferenceKey.self) { measured in
            slotCache.slots = measured
        }
        .onChange(of: chips.isEmpty) { _, isEmpty in
            if isEmpty {
                slotCache.slots = []
            }
        }
        .onDrop(
            of: [UTType.utf8PlainText, UTType.plainText],
            delegate: WellDropDelegate(
                model: model, zone: zone, slotCache: slotCache, targeted: $targeted, insertion: $insertion)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(zone.title)
    }

    private func payload(of chip: WellChip) -> String? {
        if let key = chip.arrangementKey {
            return WellPayload.item(key)
        }
        if case .newItems = chip.kind {
            return WellPayload.newItems
        }
        return nil
    }

    private func chipOpacity(for chip: WellChip, picture: ItemPicture?) -> Double {
        if chip.isImmovableSystemItem {
            return 0.48
        }
        // Keep real captured menu bar text crisp when drag posting is paused (R3, R4).
        if chip.kind != .newItems && !model.acceptsItems {
            return picture != nil ? 0.85 : 0.55
        }
        return 1
    }

    private func icon(of chip: WellChip) -> NSImage? {
        chip.bundleIdentifier.flatMap(appIcon)
    }
}

/// Unified drop handling per zone: validates in-process payloads synchronously and drives the insertion caret.
@MainActor
private struct WellDropDelegate: DropDelegate {
    let model: ZoneWellsModel
    let zone: Zone
    let slotCache: WellSlotCache
    @Binding var targeted: Bool
    @Binding var insertion: WellInsertion?

    private static let dropTypes: [UTType] = [.utf8PlainText, .plainText]

    func validateDrop(info: DropInfo) -> Bool {
        guard info.hasItemsConforming(to: Self.dropTypes),
            let payload = model.dragSession.activePayload
        else { return false }
        return model.acceptsPayload(payload)
    }

    func dropEntered(info: DropInfo) {
        _ = updateTarget(info: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard info.hasItemsConforming(to: Self.dropTypes),
            let payload = model.dragSession.activePayload,
            model.acceptsPayload(payload)
        else {
            targeted = false
            insertion = nil
            return DropProposal(operation: .forbidden)
        }
        guard updateTarget(info: info) else {
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: WellPayload.isPaletteCreation(payload) ? .copy : .move)
    }

    func dropExited(info: DropInfo) {
        targeted = false
        insertion = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        let hasInternal = info.hasItemsConforming(to: Self.dropTypes)
        let point = ScreenPoint(x: Double(info.location.x), y: Double(info.location.y))
        let lockedFrom = model.trailingLockedStart(in: zone)
        if WellDropTarget.isOverLockedTail(at: point, in: slotCache.slots, lockedFrom: lockedFrom) {
            targeted = false
            insertion = nil
            _ = model.dragSession.consume(hasInternalType: hasInternal)
            return false
        }
        let before = currentInsertion(
            for: model.dragSession.activePayload, at: point, lockedFrom: lockedFrom)?.beforeIndex
        targeted = false
        insertion = nil
        guard let payload = model.dragSession.consume(hasInternalType: hasInternal), model.acceptsPayload(payload)
        else { return false }
        return model.drop(payload, in: zone, before: before)
    }

    @discardableResult
    private func updateTarget(info: DropInfo) -> Bool {
        let payload = model.dragSession.activePayload
        let point = ScreenPoint(x: Double(info.location.x), y: Double(info.location.y))
        let lockedFrom = model.trailingLockedStart(in: zone)
        if WellDropTarget.isOverLockedTail(at: point, in: slotCache.slots, lockedFrom: lockedFrom) {
            targeted = false
            insertion = nil
            return false
        }
        targeted = true
        insertion = currentInsertion(for: payload, at: point, lockedFrom: lockedFrom)
        return true
    }

    private func currentInsertion(for payload: String?, at point: ScreenPoint, lockedFrom: Int?) -> WellInsertion? {
        guard let payload else { return nil }
        let placesAtSlot =
            WellPayload.key(of: payload) != nil
            || (WellPayload.isPaletteCreation(payload) && model.acceptsItems && model.layout.editorArrangement != nil)
        guard placesAtSlot else { return nil }
        return WellDropTarget.insertion(at: point, in: slotCache.slots, lockedFrom: lockedFrom)
    }
}

/// Chip context menu (`SPEC-001` R3): zone/step moves plus delegated click, Focus allowlist, Group assignment and
/// own-item quick actions, matching `ZoneWellsModel.makeContextMenu`.
struct ChipMenu: View {
    let model: ZoneWellsModel
    let chip: WellChip
    let zone: Zone
    let chips: [WellChip]

    var body: some View {
        if let key = chip.arrangementKey {
            let items = chips.compactMap(\.arrangementKey)
            let index = items.firstIndex(of: key)
            Button(String(localized: "Move Left", bundle: .module)) { model.moveLeft(key) }
                .disabled(!model.acceptsItems || (index.map { $0 == 0 } ?? true))
            Button(String(localized: "Move Right", bundle: .module)) { model.moveRight(key) }
                .disabled(!model.acceptsItems || (index.map { $0 >= items.count - 1 } ?? true))
            Divider()
            ForEach(Zone.wellOrder.filter { $0 != zone }, id: \.self) { other in
                Button(String(localized: "Move to \(other.title)", bundle: .module)) { model.move(key, to: other) }
                    .disabled(!model.acceptsItems)
            }

            switch chip.kind {
            case .item:
                Divider()
                let canClick = model.canClickInMenuBar(for: key, in: zone)
                Button(String(localized: "Click in Menu Bar", bundle: .module)) {
                    model.triggerClickInMenuBar(key, in: zone, button: .left)
                }
                .disabled(!canClick)
                Button(String(localized: "Right-Click in Menu Bar", bundle: .module)) {
                    model.triggerClickInMenuBar(key, in: zone, button: .right)
                }
                .disabled(!canClick)
                Divider()
                Toggle(
                    String(localized: "Keep Visible in Focus Mode", bundle: .module),
                    isOn: Binding(
                        get: { model.isKeptInFocusMode(key) },
                        set: { _ in model.toggleFocusAllowlist(key) })
                )
                .disabled(!model.canToggleFocusAllowlist)
                Menu(String(localized: "Group", bundle: .module)) {
                    let current = model.ownItems?.items.group(containing: key)
                    Button {
                        model.assignGroup(nil, for: key)
                    } label: {
                        if current == nil {
                            Label(String(localized: "None", bundle: .module), systemImage: "checkmark")
                        } else {
                            Text("None", bundle: .module)
                        }
                    }
                    .disabled(!model.canAssignGroup || current == nil)
                    if let groups = model.ownItems?.items.groups, !groups.isEmpty {
                        Divider()
                        ForEach(groups) { group in
                            let groupTitle =
                                group.name.isEmpty ? String(localized: "Group", bundle: .module) : group.name
                            Button {
                                model.assignGroup(group.id, for: key)
                            } label: {
                                if current?.id == group.id {
                                    Label(groupTitle, systemImage: "checkmark")
                                } else {
                                    Text(verbatim: groupTitle)
                                }
                            }
                            .disabled(!model.canAssignGroup)
                        }
                    }
                }
                Divider()
                Button(String(localized: "Shortcut…", bundle: .module)) {
                    model.openSection(.shortcuts)
                }

            case .spacer(let id):
                Divider()
                let currentStyle =
                    model.ownItems?.items.spacers.first(where: { $0.id == id })?.style ?? chip.spacerStyle
                ForEach(SpacerStyle.allCases, id: \.self) { style in
                    Button {
                        model.setSpacerStyle(style, id: id)
                    } label: {
                        if currentStyle == style {
                            Label(style.menuTitle, systemImage: "checkmark")
                        } else {
                            Text(style.menuTitle)
                        }
                    }
                    .disabled(model.ownItems == nil || model.layout.editBlock != nil)
                }
                Divider()
                Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                    model.deleteSpacer(id)
                }
                .disabled(model.ownItems == nil || model.layout.editBlock != nil)

            case .group(let id):
                Divider()
                Button(String(localized: "Configure Group…", bundle: .module)) {
                    model.openSection(.secondaryBar)
                }
                Divider()
                Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                    model.deleteGroup(id)
                }
                .disabled(!model.canDeleteGroup(id))

            case .widget(let id):
                Divider()
                Button(String(localized: "Run Widget", bundle: .module)) {
                    model.runWidget(id)
                }
                .disabled(model.ownItems == nil)
                Toggle(
                    String(localized: "Enabled", bundle: .module),
                    isOn: Binding(
                        get: { model.ownItems?.items.widgets.first(where: { $0.id == id })?.isEnabled ?? true },
                        set: { _ in model.toggleWidgetEnabled(id) })
                )
                .disabled(model.ownItems == nil || model.layout.editBlock != nil)
                Button(String(localized: "Configure Widgets…", bundle: .module)) {
                    model.openSection(.widgets)
                }
                Divider()
                Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                    model.deleteWidget(id)
                }
                .disabled(model.ownItems == nil || model.layout.editBlock != nil)

            case .locked, .system, .newItems:
                EmptyView()
            }
        }
    }
}

/// AppKit drag host for a single zone well chip (`SPEC-FURL-2026-11-17-002` R1): starts an internal
/// `NSDraggingSession` after `>= 2.5 pt` without waiting for SwiftUI `.onDrag` inside a horizontal `ScrollView`,
/// clears `WellDragSession` on every session termination, enforces a `28 × 24 pt` hit box via overlay sizing,
/// and forwards scroll-wheel and context-menu events up the responder chain.
final class WellDragSourceView: NSView, NSDraggingSource {
    static let dragThreshold: CGFloat = 2.5
    static let minimumHitSize = CGSize(width: 28, height: 24)

    var payload: String?
    var isEnabled = false
    weak var session: WellDragSession?
    var previewPointScale: Double? = nil
    var previewImage: () -> NSImage? = { nil }

    private var mouseDownPoint: NSPoint?
    private var dragStarted = false

    static func operationMask(for context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy] : []
    }

    static func makePasteboardItem(for payload: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(payload, forType: NSPasteboard.PasteboardType(WellPayload.dragTypeIdentifier))
        return item
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled else { return nil }
        let local = superview != nil ? convert(point, from: superview) : point
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            mouseDownPoint = nil
            dragStarted = false
            nextResponder?.mouseDown(with: event)
            return
        }
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled, !dragStarted, let start = mouseDownPoint, let payload else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) >= Self.dragThreshold else { return }

        dragStarted = true
        session?.begin(payload)
        let pasteboardItem = Self.makePasteboardItem(for: payload)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let preview = previewImage() ?? fallbackPreviewImage()
        let size = WellChipLayout.dragPreviewSize(for: preview.size, pointScale: previewPointScale)
        let frame = NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height)
        draggingItem.setDraggingFrame(frame, contents: preview)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        let didDrag = dragStarted
        mouseDownPoint = nil
        if !didDrag {
            nextResponder?.mouseUp(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        nextResponder?.rightMouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        Self.operationMask(for: context)
    }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        finishDragSession()
    }

    func finishDragSession() {
        dragStarted = false
        mouseDownPoint = nil
        session?.clear()
    }

    private func fallbackPreviewImage() -> NSImage {
        let size = NSSize(width: 22, height: 20)
        return NSImage(size: size, flipped: false) { rect in
            NSColor.controlAccentColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            return true
        }
    }
}

struct WellDragSourceOverlay: NSViewRepresentable {
    let payload: String
    let isEnabled: Bool
    let session: WellDragSession
    let toolTip: String?
    var previewPointScale: Double? = nil
    let previewImage: () -> NSImage?

    func makeNSView(context: Context) -> WellDragSourceView {
        let view = WellDragSourceView()
        updateView(view)
        return view
    }

    func updateNSView(_ nsView: WellDragSourceView, context: Context) {
        updateView(nsView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WellDragSourceView, context: Context) -> CGSize? {
        CGSize(
            width: max(proposal.width ?? 0, WellDragSourceView.minimumHitSize.width),
            height: max(proposal.height ?? 0, WellDragSourceView.minimumHitSize.height))
    }

    private func updateView(_ view: WellDragSourceView) {
        view.payload = payload
        view.isEnabled = isEnabled
        view.session = session
        view.toolTip = toolTip
        view.previewPointScale = previewPointScale
        view.previewImage = previewImage
    }
}

/// A chip that drags its in-process payload when enabled via AppKit `NSDraggingSource`.
struct ChipDrag: ViewModifier {
    let payload: String?
    let enabled: Bool
    let session: WellDragSession
    var toolTip: String? = nil
    var previewPointScale: Double? = nil
    var previewImage: () -> NSImage? = { nil }

    func body(content: Content) -> some View {
        if let payload, enabled {
            content
                .overlay {
                    WellDragSourceOverlay(
                        payload: payload,
                        isEnabled: true,
                        session: session,
                        toolTip: toolTip,
                        previewPointScale: previewPointScale,
                        previewImage: previewImage)
                }
        } else {
            content
        }
    }
}

private extension WellChip {
    var helpText: String {
        switch kind {
        case .newItems:
            String(
                localized: "New items go to this zone. Drag this to another zone to change it.", bundle: .module)
        case .spacer:
            String(localized: "Spacer — drag between zones or right-click to style.", bundle: .module)
        case .group:
            [String(localized: "Group", bundle: .module), itemName].compactMap { $0 }.joined(separator: " — ")
        case .widget:
            [String(localized: "Widget", bundle: .module), itemName].compactMap { $0 }.joined(separator: " — ")
        case .system, .locked:
            String(localized: "\(appName), which macOS keeps in place", bundle: .module)
        case .item:
            [appName, itemName].compactMap { $0 }.joined(separator: " — ")
        }
    }
}

/// One chip on the menu-bar strip: its captured menu bar picture at native Retina proportions (else its app's
/// icon cleanly without extra card borders), a compact New items badge, or a dashed slot for a spacer.
struct ChipView: View {
    let chip: WellChip
    let picture: ItemPicture?
    let appIcon: NSImage?
    let darkTrack: Bool

    var body: some View {
        switch chip.kind {
        case .newItems:
            Label(String(localized: "New items", bundle: .module), systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .frame(height: WellChipLayout.trackContentHeight)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        // Opaque, so its white label keeps 4.5:1 over a light strip (R11).
                        .fill(Color.accentColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
                )
                .help(chip.helpText)
        case .spacer:
            let spacerWidth = min(max(chip.width ?? 16, 14), 64)
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(darkTrack ? Color.white.opacity(0.55) : Color.black.opacity(0.50))
                switch chip.spacerStyle {
                case .blank:
                    EmptyView()
                case .line:
                    Capsule()
                        .fill(darkTrack ? Color.white.opacity(0.75) : Color.black.opacity(0.65))
                        .frame(width: 1.5, height: 12)
                case .dot:
                    Circle()
                        .fill(darkTrack ? Color.white.opacity(0.80) : Color.black.opacity(0.70))
                        .frame(width: 4, height: 4)
                }
            }
            .frame(width: spacerWidth, height: 22)
            .help(chip.helpText)
            .accessibilityLabel(String(localized: "Spacer", bundle: .module))
        case .group, .widget:
            HStack(spacing: 4) {
                Image(systemName: chip.symbol ?? "square.stack")
                    .font(.system(size: 13, weight: .medium))
                if let itemName = chip.itemName, !itemName.isEmpty {
                    Text(verbatim: itemName)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(darkTrack ? Color.white.opacity(0.95) : Color.black.opacity(0.85))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(darkTrack ? Color.white.opacity(0.16) : Color.black.opacity(0.10))
            )
            .help(chip.helpText)
            .accessibilityLabel(chip.helpText)
        case .item, .system, .locked:
            chipContent
                .help(chip.helpText)
                .accessibilityLabel(chip.helpText)
        }
    }

    @ViewBuilder private var chipContent: some View {
        let size = WellChipLayout.size(
            for: picture, chipWidth: chip.width, trackContentHeight: WellChipLayout.trackContentHeight)
        if let picture, let image = WellPictureImageCache.shared.image(for: picture.png) {
            let iconView = Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size.width, height: size.height)
            let styledView = Group {
                if picture.hasTransparentBackground {
                    iconView
                        .padding(.horizontal, 1)
                        .background {
                            if picture.needsContrastingBacking(darkAppearance: darkTrack) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        darkTrack
                                            ? Color.white.opacity(0.86)
                                            : Color(red: 0.125, green: 0.137, blue: 0.165, opacity: 0.88))
                            }
                        }
                } else {
                    iconView
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            styledView
                .frame(height: WellChipLayout.trackContentHeight)
        } else {
            fallbackView
                .frame(width: 24, height: WellChipLayout.trackContentHeight)
        }
    }

    @ViewBuilder private var fallbackView: some View {
        if let appIcon {
            Image(nsImage: appIcon)
                .renderingMode(appIcon.isTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .foregroundStyle(darkTrack ? Color.white.opacity(0.92) : Color.black.opacity(0.85))
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: "menubar.rectangle")
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 18)
                .foregroundStyle(darkTrack ? Color.white.opacity(0.85) : Color.black.opacity(0.75))
        }
    }
}

/// The Palette (R1, R4): Spacer, Group and Widget pills to drag directly into any zone slot.
struct WellPalette: View {
    let model: ZoneWellsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                palettePill(
                    title: String(localized: "Spacer", bundle: .module),
                    symbol: "arrow.left.and.right",
                    payload: WellPayload.spacer,
                    enabled: true,
                    tip: String(localized: "Drag a spacer into a zone to add one.", bundle: .module))
                palettePill(
                    title: String(localized: "Group", bundle: .module),
                    symbol: ItemGroup.standardSymbol,
                    payload: WellPayload.group,
                    enabled: model.acceptsItems,
                    tip: String(localized: "Drag a group into a zone to add one.", bundle: .module))
                palettePill(
                    title: String(localized: "Widget", bundle: .module),
                    symbol: "star",
                    payload: WellPayload.widget,
                    enabled: model.acceptsItems,
                    tip: String(localized: "Drag a widget into a zone to add one.", bundle: .module))
                Text("Drag into a zone to add at that spot.", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func palettePill(
        title: String, symbol: String, payload: String, enabled: Bool, tip: String
    ) -> some View {
        Label(title, systemImage: symbol)
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .fixedSize(horizontal: true, vertical: false)
            .background(Capsule().fill(Color.accentColor.opacity(enabled ? 1 : 0.42)))
            .modifier(
                ChipDrag(
                    payload: payload,
                    enabled: enabled,
                    session: model.dragSession,
                    toolTip: tip))
    }
}
