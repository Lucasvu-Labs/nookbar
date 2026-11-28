import Foundation

/// Where NookBar lays its press shields (HIDE-35, SPEC-FURL-2026-11-24-002, ADR-FURL-2026-11-26-006). While the mouse is
/// held on a status item, macOS 27 draws a pressed capsule over the item's whole window, whatever the item's button
/// does, so the long item that fills a collapsed zone's empty stretch greys from end to end (finding 42). A shield is a
/// transparent window of NookBar's own, one level above the menu bar, that takes the press first.
public enum PressShield {
    /// What the shields need of NookBar's own items, as `ZonesController` knows them.
    public struct Facts: Equatable, Sendable {
        /// Each item as AppKit reports it, the icon among them.
        public var frames: [ControlItem: ControlFrame]
        public var lengths: [ControlItem: Double]
        /// NookBar's items are placed and no change of the zones is under way.
        public var settled: Bool
        /// The long items the last check set aside: AppKit's frames for them are not where the bar shows them.
        public var setAside: Set<ControlItem>

        public init(
            frames: [ControlItem: ControlFrame], lengths: [ControlItem: Double], settled: Bool,
            setAside: Set<ControlItem>
        ) {
            self.frames = frames
            self.lengths = lengths
            self.settled = settled
            self.setAside = setAside
        }
    }

    /// The longest NookBar makes a divider or extension while its zone shows: a lined divider or an arrow, 9 pt.
    public static let longestShown = max(DividerLength.shown, DividerLength.lined, DividerLength.arrow)

    /// Window level for `PressShieldPanel`: `menuLevel + 1` on macOS 27+, and `max(menuLevel, statusLevel) + 1` on macOS 26.
    public static func windowLevel(menuLevel: Int, statusLevel: Int, osMajorVersion: Int) -> Int {
        osMajorVersion >= 27 ? menuLevel + 1 : max(menuLevel, statusLevel) + 1
    }

    /// How far left of its window the leftmost shield on a bar reaches while one item of a pair is drawn there. macOS
    /// takes a press up to 3.5 pt left of the item's window as the item's, half the 7 pt gap to MenuBarAgent's «
    /// (measured on 2026-11-24: a press 3 pt left of the window greyed the item, one 4 pt left did not), so the shield
    /// goes one whole point further and still ends 3 pt short of the «.
    public static let reach = 4.0

    /// The shield of each divider or extension that needs one, in AppKit's screen coordinates (R1, R2). None unless the
    /// zones are settled. An item gets one while it is longer than a shown zone makes it, on, drawn, away from AppKit's
    /// placeholder at x 0 and not set aside, and its window's right end is on the menu bar of a display that keeps its
    /// bar on screen. The shield covers that window across the bar's height, from the display's left edge at the least,
    /// and ends at the left edge of NookBar's icon; while the icon is drawn, an item on another bar than the icon's, or
    /// one the icon is not right of, gets none. The only long item drawn on a bar, as the right item of a collapsed pair is while macOS keeps
    /// everything on its left out of view, has its shield reach `reach` further left; with another long item drawn there
    /// each keeps to its own window. On the bar of a display narrower than the widest, the longer item of an uneven pair
    /// gets none, set aside yet or not: that bar keeps it at an old place and never lays it out (findings 39 and 41), so
    /// its frame there is not where the bar shows it, even before a check has said so (review F1). The icon itself never
    /// gets one.
    ///
    /// The Hidden zone's filler gets a shield of its own, whatever its length, while it is drawn against the left edge
    /// of an extension that has one: its window is part of the same empty stretch, and takes a press at 0 pt too (R7 of
    /// SPEC-FURL-2026-11-24-004). The reach then goes to the leftmost shield on the bar, and a filler never counts as
    /// "another long item": with one item of a pair drawn there, nothing else is in view on its left.
    public static func rects(for facts: Facts, displays: [DisplayMetrics]) -> [ControlItem: ScreenRect] {
        guard facts.settled else { return [:] }
        let widest = displays.map { $0.frame.width.rounded() }.max() ?? 0
        var found: [(control: ControlItem, bar: ScreenRect, left: Double, right: Double)] = []
        for (control, item) in facts.frames where control.zone != nil && !control.isFiller {
            guard let length = facts.lengths[control], length > longestShown, !facts.setAside.contains(control),
                item.drawn, item.visible, item.frame.width > 0, item.frame.minX != 0,
                let display = display(holding: item.frame, in: displays)
            else { continue }
            if display.frame.width.rounded() < widest, let other = partner(of: control),
                let otherLength = facts.lengths[other], length > otherLength
            {
                continue
            }
            let bar = MenuBarGeometry.menuBar(on: display).rect
            let left = max(item.frame.minX, bar.minX)
            var right = min(item.frame.maxX, bar.maxX)
            if let icon = facts.frames[.icon], icon.drawn, icon.visible, icon.frame.width > 0 {
                // macOS moves NookBar's windows to another display's bar one after another (finding 37): a long item
                // that still reads on another bar than the icon's is on its way, not where a bar shows it.
                guard holds(bar, icon.frame), icon.frame.minX > left else { continue }
                right = min(right, icon.frame.minX)
            }
            guard right > left else { continue }
            found.append((control, bar, left, right))
        }
        // A filler against a shielded extension's window extends the stretch to its own left edge.
        for zone in Zone.allCases {
            guard let filler = ControlItem.filler(of: zone), let extensionItem = ControlItem.extensionItem(of: zone),
                let beside = found.first(where: { $0.control == extensionItem }),
                let extensionFrame = facts.frames[extensionItem]?.frame, let item = facts.frames[filler],
                !facts.setAside.contains(filler), item.drawn, item.visible, item.frame.width > 0,
                item.frame.minX != 0, abs(item.frame.maxX - extensionFrame.minX) <= ControlCheck.tolerance
            else { continue }
            let left = max(item.frame.minX, beside.bar.minX)
            guard beside.left > left else { continue }
            found.append((filler, beside.bar, left, beside.left))
        }
        var rects: [ControlItem: ScreenRect] = [:]
        for shield in found {
            let onBar = found.filter { $0.bar == shield.bar }
            let alone = onBar.filter { !$0.control.isFiller }.count == 1
            let leftmost = onBar.allSatisfy { $0.left >= shield.left }
            let left = alone && leftmost ? max(shield.left - reach, shield.bar.minX) : shield.left
            rects[shield.control] = ScreenRect(
                x: left, y: shield.bar.minY, width: shield.right - left, height: shield.bar.height)
        }
        return rects
    }

    /// The display whose menu bar holds `frame`'s right end, as status items are laid out from each bar's right edge. A
    /// display whose bar hides itself is none: nothing follows the bar as it slides away, so a shield there could stay
    /// over an app and take its presses, which is why the style's overlays leave such a display alone too
    /// (`StyleGeometry.paints(on:)`, R2.g).
    private static func display(holding frame: ScreenRect, in displays: [DisplayMetrics]) -> DisplayMetrics? {
        displays.first { StyleGeometry.paints(on: $0) && holds(MenuBarGeometry.menuBar(on: $0).rect, frame) }
    }

    /// The other item of `control`'s pair: a zone's divider for its extension, and its extension for its divider.
    private static func partner(of control: ControlItem) -> ControlItem? {
        guard let zone = control.zone else { return nil }
        return control.isExtension ? ControlItem.divider(of: zone) : ControlItem.extensionItem(of: zone)
    }

    /// Whether `frame` overlaps `bar`'s height and its right end lies within `bar`'s width.
    private static func holds(_ bar: ScreenRect, _ frame: ScreenRect) -> Bool {
        bar.height > 0 && frame.maxY > bar.minY && frame.minY < bar.maxY && frame.maxX > bar.minX
            && frame.maxX <= bar.maxX
    }

    /// The log's line for the shields now laid, left to right: NookBar's own item names and numbers only (R3.b).
    public static func logLine(_ rects: [ControlItem: ScreenRect]) -> String {
        guard !rects.isEmpty else { return "Press shield: off" }
        let parts = rects.sorted { ($0.value.minX, $0.key.rawValue) < ($1.value.minX, $1.key.rawValue) }
            .map { "\($0.key.rawValue) at x \(Int($0.value.minX)), \(Int($0.value.width)) pt" }
        return "Press shield: on over " + parts.joined(separator: "; ")
    }
}
