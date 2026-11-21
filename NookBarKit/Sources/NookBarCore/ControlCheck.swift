/// One of NookBar's items as AppKit reports it: the frame of its window, whether that window is drawn (its occlusion
/// state includes visible: an item that does not fit in the bar is not), and the item's `isVisible`.
public struct ControlFrame: Equatable, Sendable {
    public var frame: ScreenRect
    public var drawn: Bool
    public var visible: Bool

    public init(frame: ScreenRect, drawn: Bool = true, visible: Bool = true) {
        self.frame = frame
        self.drawn = drawn
        self.visible = visible
    }
}

/// What NookBar learns about its own items from AppKit, with no permission and nothing read from another app (HIDE-23,
/// HIDE-31, ADR-FURL-2026-11-21-003).
public enum ControlCheck {
    public enum Placement: Equatable, Sendable {
        /// An item is not created yet, or still at AppKit's placeholder: at x 0, or at the x of another item.
        case placing
        /// The icon, a divider or an extension is turned off (`isVisible` false), as System Settings can do: NookBar
        /// never turns its own items off.
        case missing(ControlItem)
        /// The items that are drawn are not in the order of the bar: the always-hidden pair, then the hidden pair, then
        /// the icon; or a pair's divider and extension, both drawn, do not touch.
        case outOfOrder
        case inOrder
        /// NookBar's windows are on a display narrower than the widest with a zone collapsed with its long even pair,
        /// which that bar cannot hold: the order, the placing and a drop are not judged there (R2 of
        /// SPEC-FURL-2026-11-21-009).
        case unjudged
    }

    public struct Report: Equatable, Sendable {
        public var placement: Placement
        /// A long item that macOS dropped: its frame still starts where it was but reaches over the item on its right.
        public var dropped: ControlItem?
        /// The icon is turned on but not drawn, the order right: macOS had no room for it.
        public var iconWithoutRoom: Bool
        /// Hidden is collapsed but both items of its pair are still drawn, so items on their left may still show.
        public var hiddenMayShow: Bool
        /// The long items of uneven collapsed pairs that a narrower display's bar keeps at their old place, in the
        /// order of the bar: the collapsed state there, never a drop (R2 of SPEC-FURL-2026-11-20-001). With `unjudged`,
        /// every item of the long even pairs collapsed, the always-hidden pair first, each divider before its extension
        /// (R2 of SPEC-FURL-2026-11-21-009).
        public var setAside: [ControlItem]

        public init(
            placement: Placement, dropped: ControlItem? = nil, iconWithoutRoom: Bool = false,
            hiddenMayShow: Bool = false, setAside: [ControlItem] = []
        ) {
            self.placement = placement
            self.dropped = dropped
            self.iconWithoutRoom = iconWithoutRoom
            self.hiddenMayShow = hiddenMayShow
            self.setAside = setAside
        }
    }

    /// What NookBar expects of its items as it reads them: the lengths it set, and whether its windows are on a display
    /// narrower than the widest one connected, whose bar may keep an uneven pair's long item at its old place and cannot
    /// hold an even pair collapsed at the widest display's length.
    public struct Expectation: Equatable, Sendable {
        public var lengths: [ControlItem: Double]
        public var narrowerBar: Bool

        public init(lengths: [ControlItem: Double], narrowerBar: Bool) {
            self.lengths = lengths
            self.narrowerBar = narrowerBar
        }
    }

    /// How far apart two frames may be and still count as edge to edge.
    public static let tolerance = 2.0
    /// How much wider than its length an item's window is (finding 25).
    public static let windowPadding = 16.0

    /// Reads `frames`, which hold the items NookBar has created, with `visibility` the zones it shows. Only items that
    /// are turned on and drawn tell their place: the others keep a stale frame. A zone's divider and extension may sit
    /// either way round, since each pair hides what is left of it once its left item no longer fits.
    public static func check(_ frames: [ControlItem: ControlFrame], visibility: ZoneVisibility) -> Report {
        check(frames, visibility: visibility, expecting: nil)
    }

    /// `check(_:visibility:)`, told what NookBar expects (R2 of SPEC-FURL-2026-11-20-001 and of
    /// SPEC-FURL-2026-11-21-009, ADR-FURL-2026-11-21-003). An item turned off, then an item not made, are read first. On
    /// a display narrower than the widest, a zone collapsed with its long even pair is more than that bar holds: it drops
    /// the pair, reads it unplaced or out of order, or keeps a long item at its old place (findings 37 to 39), so nothing
    /// else is judged there (`unjudged`). Otherwise a bar may keep an uneven collapsed pair's long item at its old place,
    /// reaching over its neighbour: on a narrower display that is the collapsed state, so the item is set aside; on the
    /// widest it is a real drop. Placing is read on every frame, the order on every frame but those items, and an overlap
    /// left once the set-aside items are out is still a drop.
    public static func check(
        _ frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, expecting: Expectation?
    ) -> Report {
        for item in ControlItem.allCases {
            if let frame = frames[item], !frame.visible {
                return Report(placement: .missing(item))
            }
        }
        let made = ControlItem.allCases.compactMap { item in frames[item].map { (item, $0) } }
        guard made.count == ControlItem.allCases.count else { return Report(placement: .placing) }
        if let expecting, expecting.narrowerBar {
            let evenPairs = longEvenPairs(visibility: visibility, expecting: expecting)
            if !evenPairs.isEmpty {
                return Report(
                    placement: .unjudged, iconWithoutRoom: frames[.icon].map { $0.visible && !$0.drawn } ?? false,
                    hiddenMayShow: !visibility.isShown(.hidden), setAside: evenPairs)
            }
        }
        let visible = made.filter { $0.1.visible }
        var drawn = visible.filter { $0.1.drawn }.sorted { $0.1.frame.minX < $1.1.frame.minX }
        let xs = drawn.map(\.1.frame.minX)
        if visible.contains(where: { $0.1.frame.minX == 0 }) || Set(xs).count < xs.count {
            return Report(placement: .placing)
        }
        // A long item kept at its old place is no item out of order: its frame is not where the bar shows it (R2).
        let kept =
            expecting.map { longItemsKept(drawn, icon: frames[.icon], visibility: visibility, expecting: $0) } ?? []
        let placed = drawn.filter { !kept.contains($0.0) }
        for (left, right) in zip(placed, placed.dropFirst()) where rank(left.0) > rank(right.0) {
            return Report(placement: .outOfOrder)
        }
        var setAside: [ControlItem] = []
        if let first = kept.first {
            // On the widest display's bar a long item kept at its old place is a real drop (R3).
            guard expecting?.narrowerBar == true else { return Report(placement: .inOrder, dropped: first) }
            if let left = firstOverlap(in: placed) {
                return Report(placement: .inOrder, dropped: left)
            }
            setAside = kept
            drawn = placed
        } else if let dropped = firstOverlap(in: drawn) {
            return Report(placement: .inOrder, dropped: dropped)
        }
        let drawnFrames = Dictionary(uniqueKeysWithValues: drawn)
        for zone in [Zone.alwaysHidden, .hidden] where !touching(zone, in: drawnFrames) {
            return Report(placement: .outOfOrder)
        }
        let icon = frames[.icon]
        let hiddenPair = [ControlItem.hiddenDivider, .hiddenExtension]
        let hiddenPairDrawn = hiddenPair.allSatisfy { drawnFrames[$0] != nil }
        // With Hidden's long item set aside, its short item still drawn means that item did not leave view.
        let shortStillDrawn =
            hiddenPair.contains { setAside.contains($0) } && hiddenPair.contains { drawnFrames[$0] != nil }
        return Report(
            placement: .inOrder,
            iconWithoutRoom: icon.map { $0.visible && !$0.drawn } ?? false,
            hiddenMayShow: !visibility.isShown(.hidden) && (hiddenPairDrawn || shortStillDrawn),
            setAside: setAside)
    }

    /// Left to right: the always-hidden pair, the hidden pair, the icon.
    private static func rank(_ item: ControlItem) -> Int {
        switch item.zone {
        case .alwaysHidden: 0
        case .hidden: 1
        case .visible, nil: 2
        }
    }

    /// The items of each zone collapsed with a long even pair, the always-hidden pair first, each divider before its
    /// extension (R2 of SPEC-FURL-2026-11-21-009): both items set to one length longer than `DividerLength.lined`.
    private static func longEvenPairs(visibility: ZoneVisibility, expecting: Expectation) -> [ControlItem] {
        [Zone.alwaysHidden, .hidden].filter { !visibility.isShown($0) }.flatMap { zone -> [ControlItem] in
            guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone),
                let dividerLength = expecting.lengths[divider], let extensionLength = expecting.lengths[extensionItem],
                dividerLength == extensionLength, dividerLength > DividerLength.lined
            else { return [] }
            return [divider, extensionItem]
        }
    }

    /// The left item of the first two drawn items, left to right, where one reaches over the next.
    private static func firstOverlap(in drawn: [(ControlItem, ControlFrame)]) -> ControlItem? {
        zip(drawn, drawn.dropFirst()).first { left, right in
            left.1.frame.maxX > right.1.frame.minX + tolerance
        }?.0.0
    }

    /// The long items, at most one per collapsed zone, that a bar keeps at their old place: the longer item of an uneven
    /// pair, drawn, as wide as its length plus `windowPadding`, left of the icon when the icon is drawn, and reaching
    /// over its right neighbour or reached over by a long item kept itself. In the order of the bar.
    private static func longItemsKept(
        _ drawn: [(ControlItem, ControlFrame)], icon: ControlFrame?, visibility: ZoneVisibility,
        expecting: Expectation
    ) -> [ControlItem] {
        let iconMinX = icon.flatMap { $0.drawn ? $0.frame.minX : nil }
        var kept: [(index: Int, item: ControlItem)] = []
        for zone in [Zone.alwaysHidden, .hidden] where !visibility.isShown(zone) {
            guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone),
                let dividerLength = expecting.lengths[divider],
                let extensionLength = expecting.lengths[extensionItem],
                dividerLength != extensionLength, min(dividerLength, extensionLength) > DividerLength.lined
            else { continue }
            let long = dividerLength > extensionLength ? divider : extensionItem
            guard let index = drawn.firstIndex(where: { $0.0 == long }) else { continue }
            let frame = drawn[index].1.frame
            guard abs(frame.width - (max(dividerLength, extensionLength) + windowPadding)) <= tolerance else {
                continue
            }
            if let iconMinX, frame.minX >= iconMinX { continue }
            let reachesOver = index + 1 < drawn.count && frame.maxX > drawn[index + 1].1.frame.minX + tolerance
            // Reached over counts only from a long item kept itself, as the always-hidden divider's old frame over the
            // hidden one's with the icon not drawn: a short item reaching over it is a drop (review F9).
            let reachedOver =
                index > 0 && kept.contains { $0.index == index - 1 }
                && drawn[index - 1].1.frame.maxX > frame.minX + tolerance
            if reachesOver || reachedOver {
                kept.append((index, long))
            }
        }
        return kept.sorted { $0.index < $1.index }.map(\.item)
    }

    /// Whether `zone`'s divider and extension touch, either way round, when both are drawn; true otherwise.
    public static func touching(_ zone: Zone, in drawn: [ControlItem: ControlFrame]) -> Bool {
        guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone),
            let dividerFrame = drawn[divider]?.frame, let extensionFrame = drawn[extensionItem]?.frame
        else { return true }
        return abs(extensionFrame.minX - dividerFrame.maxX) <= tolerance
            || abs(dividerFrame.minX - extensionFrame.maxX) <= tolerance
    }
}
