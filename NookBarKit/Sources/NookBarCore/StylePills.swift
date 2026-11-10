import Foundation

extension StyleGeometry {
    /// How much wider than its item a pill is on each side, and how far it stays from the bar's top and bottom (Q8).
    public static let pillMargin = 2.0

    /// The frames pills go behind (R4, R4.e of slice 14): each item of `reading` with a stable name, Apple's system
    /// items, and NookBar's icon, groups and widgets; never an item known only by its place, or NookBar's dividers,
    /// extensions and spacers, which draw nothing.
    public static func pillFrames(in reading: MenuBarReading) -> [ScreenRect] {
        zip(reading.items, reading.identities).compactMap { item, identity in
            switch identity {
            case .stable, .system: item.reading.frame
            case .own(let identifier): drawsSomething(identifier) ? item.reading.frame : nil
            case .temporary: nil
            }
        }
    }

    /// Whether NookBar's own item with `identifier` draws something: the icon, a group or a widget.
    static func drawsSomething(_ identifier: String) -> Bool {
        identifier == ControlItem.icon.identifier
            || [OwnItemKind.group, .widget].contains {
                identifier.hasPrefix(ItemIdentity.ownIdentifierPrefix + $0.rawValue + ".")
            }
    }

    /// STYLE-09's pills on one overlay (R4 of slice 14): for each item frame, in the coordinates of events, that lies
    /// wholly on the overlay's bar, a rect 2 pt wider on each side and 2 pt short of the bar at its top and bottom,
    /// measured from the overlay's top-left corner; a frame not on the bar gives none. `overlay` is in AppKit's
    /// coordinates, as the window is placed; `main` is the display with the menu bar, whose top is the coordinates'
    /// origin for events.
    public static func pills(
        frames: [ScreenRect], overlay: ScreenRect, barHeight: Double, main: DisplayMetrics
    ) -> [ScreenRect] {
        let top = main.frame.maxY - (overlay.y + overlay.height)
        return frames.compactMap { frame in
            guard frame.isFinite, frame.width > 0, frame.minX >= overlay.minX, frame.maxX <= overlay.maxX,
                frame.midY >= top, frame.midY <= top + barHeight
            else { return nil }
            return ScreenRect(
                x: frame.minX - overlay.minX - pillMargin, y: pillMargin, width: frame.width + 2 * pillMargin,
                height: max(barHeight - 2 * pillMargin, 0))
        }
    }
}
