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
/// HIDE-31, ADR-FURL-2026-11-24-002).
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
        /// order of the bar: the collapsed state there, never a drop (R2 of SPEC-FURL-2026-11-20-001).
        public var setAside: [ControlItem]
        /// The Hidden zone's filler is on, drawn and against the left edge of that zone's extension, so NookBar may
        /// give it length (R4 of SPEC-FURL-2026-11-24-004).
        public var fillerInPlace: Bool
        /// The filler's window reaches over the extension on its right: macOS dropped it (R4.c).
        public var fillerDropped: Bool

        public init(
            placement: Placement, dropped: ControlItem? = nil, iconWithoutRoom: Bool = false,
            hiddenMayShow: Bool = false, setAside: [ControlItem] = [], fillerInPlace: Bool = false,
            fillerDropped: Bool = false
        ) {
            self.placement = placement
            self.dropped = dropped
            self.iconWithoutRoom = iconWithoutRoom
            self.hiddenMayShow = hiddenMayShow
            self.setAside = setAside
            self.fillerInPlace = fillerInPlace
            self.fillerDropped = fillerDropped
        }
    }

    /// What NookBar expects of its items as it reads them: the lengths it set, and whether its windows are on a display
    /// narrower than the widest one connected, whose bar may keep an uneven pair's long item at its old place.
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
    /// SPEC-FURL-2026-11-22-002, ADR-FURL-2026-11-24-002). A bar may keep an uneven collapsed pair's long item at its old
    /// place, reaching over its neighbour. On a display narrower than the widest that is the collapsed state, so the item
    /// is set aside; on the widest it is a real drop. Missing and placing are read first on every frame, the order on
    /// every frame but those items, and an overlap left once the set-aside items are out is still a drop.
    public static func check(
        _ frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, expecting: Expectation?
    ) -> Report {
        var report = judge(frames, visibility: visibility, expecting: expecting)
        report.fillerInPlace = fillerInPlace(frames)
        report.fillerDropped = fillerDropped(frames)
        return report
    }

    /// Whether the Hidden zone's filler is on, drawn, placed and against the left edge of that zone's extension, itself
    /// on and drawn (R4 of SPEC-FURL-2026-11-24-004). Only then is it part of the order check and may it take length:
    /// off, not made, at AppKit's placeholder or anywhere else on the bar, NookBar hides without it.
    public static func fillerInPlace(_ frames: [ControlItem: ControlFrame]) -> Bool {
        guard let (filler, extensionFrame) = fillerBesideExtension(frames) else { return false }
        return abs(filler.maxX - extensionFrame.minX) <= tolerance
    }

    /// Whether the filler's window starts left of the extension's and reaches over it: macOS dropped the filler, as it
    /// drops an item it has no room for (R4.c). That is never a drop of the pair's.
    public static func fillerDropped(_ frames: [ControlItem: ControlFrame]) -> Bool {
        guard let (filler, extensionFrame) = fillerBesideExtension(frames) else { return false }
        return filler.minX < extensionFrame.minX && filler.maxX > extensionFrame.minX + tolerance
    }

    /// The frames of the filler and of Hidden's extension, when both are on, drawn and placed.
    private static func fillerBesideExtension(_ frames: [ControlItem: ControlFrame]) -> (ScreenRect, ScreenRect)? {
        guard let filler = frames[.hiddenFiller], filler.visible, filler.drawn, filler.frame.width > 0,
            filler.frame.minX != 0, let extensionFrame = frames[.hiddenExtension], extensionFrame.visible,
            extensionFrame.drawn
        else { return nil }
        return (filler.frame, extensionFrame.frame)
    }

    /// The check on the five items NookBar cannot hide without, and on the filler while it is in place.
    private static func judge(
        _ frames: [ControlItem: ControlFrame], visibility: ZoneVisibility, expecting: Expectation?
    ) -> Report {
        for item in ControlItem.required {
            if let frame = frames[item], !frame.visible {
                return Report(placement: .missing(item))
            }
        }
        var made = ControlItem.required.compactMap { item in frames[item].map { (item, $0) } }
        guard made.count == ControlItem.required.count else { return Report(placement: .placing) }
        if fillerInPlace(frames), let filler = frames[.hiddenFiller] {
            made.append((.hiddenFiller, filler))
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
        // The filler is NookBar's own blank item: on, drawn and placed between a pair's two items, wherever that is,
        // it splits no pair, so no place macOS or a ⌘-drag gives it stops NookBar from hiding (R4).
        var touchFrames = drawnFrames
        if let filler = frames[.hiddenFiller], filler.visible, filler.drawn, filler.frame.width > 0,
            filler.frame.minX != 0
        {
            touchFrames[.hiddenFiller] = filler
        }
        for zone in [Zone.alwaysHidden, .hidden] where !touching(zone, in: touchFrames) {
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

    /// Whether `zone`'s divider and extension touch, either way round, when both are drawn; true otherwise. They also
    /// touch through a filler in `drawn`: its window alone between the two, edge to edge on both sides, as Hidden's
    /// divider, filler and extension sit (R6 of SPEC-FURL-2026-11-24-004), and as the filler may come to sit inside
    /// either pair, either way round, where it still splits nothing (R4). Anything else between the two splits the pair.
    public static func touching(_ zone: Zone, in drawn: [ControlItem: ControlFrame]) -> Bool {
        guard let divider = ControlItem.divider(of: zone), let extensionItem = ControlItem.extensionItem(of: zone),
            let dividerFrame = drawn[divider]?.frame, let extensionFrame = drawn[extensionItem]?.frame
        else { return true }
        let (left, right) =
            dividerFrame.minX <= extensionFrame.minX ? (dividerFrame, extensionFrame) : (extensionFrame, dividerFrame)
        if abs(right.minX - left.maxX) <= tolerance {
            return true
        }
        return ControlItem.allCases.contains { item in
            guard item.isFiller, let filler = drawn[item]?.frame else { return false }
            return abs(filler.minX - left.maxX) <= tolerance && abs(right.minX - filler.maxX) <= tolerance
        }
    }
}
