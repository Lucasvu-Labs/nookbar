import AppKit
import NookBarCore
import SwiftUI

/// Settings › Menu Bar's zones (SPEC-FURL-2026-11-09-009 R1–R3): one well per zone, Visible first, each with its chips
/// left to right; a chip drags to another well, or to another place in Visible, and a run of slice 5 moves the item.
struct ZoneWellsView: View {
    @Bindable var model: ZoneWellsModel
    let pictures: [ItemKey: ItemPicture]
    let appIcon: (String) -> NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Zone.wellOrder, id: \.self) { zone in
                VStack(alignment: .leading, spacing: 6) {
                    Label(zone.title, systemImage: zone.wellSymbol)
                        .font(.headline)
                    ZoneWell(model: model, zone: zone, pictures: pictures, appIcon: appIcon)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

extension Zone {
    /// The wells' order in Settings, as a user reads the menu bar from what shows to what hides most.
    static let wellOrder: [Zone] = [.visible, .hidden, .alwaysHidden]

    var wellSymbol: String {
        switch self {
        case .visible: "eye"
        case .hidden: "eye.slash"
        case .alwaysHidden: "eye.trianglebadge.exclamationmark"
        }
    }
}

/// One zone's well: its chips in a flowing row, or "Drag items here" while it is empty; a drop on the well puts the
/// item after the last chip, a drop on a chip puts it in front of that chip.
struct ZoneWell: View {
    let model: ZoneWellsModel
    let zone: Zone
    let pictures: [ItemKey: ItemPicture]
    let appIcon: (String) -> NSImage?
    @State private var targeted = false

    var body: some View {
        let chips = model.chips(in: zone)
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.accentColor.opacity(targeted ? 0.30 : 0.14))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(targeted ? 0.8 : 0.35), lineWidth: 1)
            if chips.isEmpty {
                Text("Drag items here", bundle: .module)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                WellFlow(spacing: 8) {
                    ForEach(Array(chips.enumerated()), id: \.element.id) { index, chip in
                        ChipView(chip: chip, picture: picture(of: chip), appIcon: icon(of: chip))
                            // An item that cannot be dragged now looks so (R3).
                            .opacity(chip.kind != .newItems && !model.acceptsItems ? 0.55 : 1)
                            .modifier(
                                ChipDrag(
                                    payload: payload(of: chip),
                                    enabled: chip.kind == .newItems || (chip.isDraggable && model.acceptsItems))
                            )
                            .dropDestination(for: String.self) { payloads, _ in
                                guard let payload = payloads.first else { return false }
                                return model.drop(payload, in: zone, before: index)
                            }
                            .contextMenu {
                                if case .item(let key) = chip.kind, model.acceptsItems {
                                    ChipMenu(model: model, key: key, zone: zone, chips: chips)
                                }
                            }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            }
        }
        .dropDestination(for: String.self) { payloads, _ in
            guard let payload = payloads.first else { return false }
            return model.drop(payload, in: zone, before: nil)
        } isTargeted: {
            targeted = $0
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(zone.title)
    }

    private func payload(of chip: WellChip) -> String? {
        switch chip.kind {
        case .item(let key): WellPayload.item(key)
        case .newItems: WellPayload.newItems
        case .system, .spacer: nil
        }
    }

    private func picture(of chip: WellChip) -> ItemPicture? {
        if case .item(let key) = chip.kind { pictures[key] } else { nil }
    }

    private func icon(of chip: WellChip) -> NSImage? {
        chip.bundleIdentifier.flatMap(appIcon)
    }
}

/// An item chip's menu: the other zones, and in Visible one place left or right.
struct ChipMenu: View {
    let model: ZoneWellsModel
    let key: ItemKey
    let zone: Zone
    let chips: [WellChip]

    var body: some View {
        if zone == .visible {
            let items = chips.compactMap { chip -> ItemKey? in
                if case .item(let key) = chip.kind { key } else { nil }
            }
            Button(String(localized: "Move Left", bundle: .module)) { model.moveLeft(key) }
                .disabled(items.first == key)
            Button(String(localized: "Move Right", bundle: .module)) { model.moveRight(key) }
                .disabled(items.last == key)
            Divider()
        }
        ForEach(Zone.wellOrder.filter { $0 != zone }, id: \.self) { other in
            Button(String(localized: "Move to \(other.title)", bundle: .module)) { model.move(key, to: other) }
        }
    }
}

/// A chip that drags its payload when it has one and may.
struct ChipDrag: ViewModifier {
    let payload: String?
    let enabled: Bool

    func body(content: Content) -> some View {
        if let payload, enabled {
            content.draggable(payload)
        } else {
            content
        }
    }
}

/// One chip: the item's picture or its app's icon in a rounded square, a lock on macOS's own items, a dashed square for
/// a spacer, a capsule for New items.
struct ChipView: View {
    let chip: WellChip
    let picture: ItemPicture?
    let appIcon: NSImage?

    var body: some View {
        switch chip.kind {
        case .newItems:
            Label(String(localized: "New items", bundle: .module), systemImage: "sparkles")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(Capsule().fill(Color.accentColor.opacity(0.35)))
                .help(
                    String(
                        localized: "New items go to this zone. Drag this to another zone to change it.", bundle: .module
                    ))
        case .spacer:
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 34)
                .help(String(localized: "A spacer. ⌘-drag it in the menu bar to move it.", bundle: .module))
                .accessibilityLabel(String(localized: "Spacer", bundle: .module))
        case .item, .system:
            ZStack(alignment: .bottomTrailing) {
                image
                    .frame(width: 22, height: 22)
                    .frame(width: 38, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                if case .system = chip.kind {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                        .padding(2)
                }
            }
            .help(name)
            .accessibilityLabel(name)
        }
    }

    private var name: String {
        if case .system = chip.kind {
            return String(localized: "\(chip.appName), which macOS keeps in place", bundle: .module)
        }
        return [chip.appName, chip.itemName].compactMap { $0 }.joined(separator: " — ")
    }

    @ViewBuilder private var image: some View {
        if let picture, let image = NSImage(data: picture.png) {
            Image(nsImage: image).resizable().scaledToFit()
        } else if let appIcon {
            Image(nsImage: appIcon).resizable().scaledToFit()
        } else {
            Image(systemName: "menubar.rectangle").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

/// The Palette (R4): a spacer to drag into a zone.
struct WellPalette: View {
    let model: ZoneWellsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label(String(localized: "Spacer", bundle: .module), systemImage: "arrow.left.and.right")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Capsule().fill(Color.accentColor.opacity(0.35)))
                    .draggable(WellPayload.spacer)
                Text("Drag a spacer into a zone to add one.", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if model.spacerToPlace {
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
    }
}

/// A row that wraps: chips left to right, onto a new line when the next one does not fit.
struct WellFlow: Layout {
    var spacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        let rows = arrange(subviews, width: width)
        let height = rows.map(\.height).reduce(0, +) + spacing * Double(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: Double) -> [(indices: [Int], height: Double)] {
        var rows: [(indices: [Int], height: Double)] = []
        var current: [Int] = []
        var x = 0.0
        var height = 0.0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.isEmpty, x + size.width > width {
                rows.append((current, height))
                current = []
                x = 0
                height = 0
            }
            current.append(index)
            x += size.width + spacing
            height = max(height, size.height)
        }
        if !current.isEmpty {
            rows.append((current, height))
        }
        return rows
    }
}
