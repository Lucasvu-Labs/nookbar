import Foundation

/// An item's picture as 64 bits, for the icon-changed rule (RULE-08; R2 of slice 14): the average hash of the picture
/// shrunk to 8 × 8 grey levels, one bit set for each level above their mean, row by row from the top left.
public struct IconHash: Equatable, Sendable {
    public static let side = 8
    /// More bits than this between two hashes, and between the new one and the old one's complement, is a change.
    public static let threshold = 12

    public let bits: UInt64

    public init(bits: UInt64) {
        self.bits = bits
    }

    /// From 64 grey levels; nil for any other count.
    public init?(grays: [UInt8]) {
        guard grays.count == Self.side * Self.side else { return nil }
        let mean = Double(grays.reduce(0) { $0 + Int($1) }) / Double(grays.count)
        var bits: UInt64 = 0
        for (index, gray) in grays.enumerated() where Double(gray) > mean {
            bits |= 1 << UInt64(index)
        }
        self.bits = bits
    }

    /// How many bits differ.
    public func distance(to other: IconHash) -> Int {
        (bits ^ other.bits).nonzeroBitCount
    }

    /// The same glyph on a bar of the other tint: light and dark swap, and so do most bits.
    public var complement: IconHash {
        IconHash(bits: ~bits)
    }

    /// Whether `new` shows another picture than `old`: more than `threshold` bits from it and from its complement,
    /// so that the bar turning light or dark is no change (R2.a, R2.b).
    public static func changed(from old: IconHash, to new: IconHash) -> Bool {
        new.distance(to: old) > threshold && new.distance(to: old.complement) > threshold
    }
}

/// One check of an icon-changed rule (R2): what it found, for the rule's state and the log, never a name or a picture.
public enum IconCheckOutcome: Equatable, Sendable {
    /// The first picture of the item, kept to compare with.
    case first
    case unchanged
    case changed
    case needsScreenRecording
    /// Check Icon Changes is off in settings.json, as after Reset All Settings: nothing is read (R2.e).
    case switchedOff
    /// NookBarScanner could not read the bar without Accessibility.
    case needsAccessibility
    /// The item is known only by its place: the rule waits (RULE-15).
    case waitingForName
    /// The item is not wholly on the bar in this reading, as in a collapsed zone: no picture is taken (R2.f).
    case offBar
    case unreadable

    public var logName: String {
        switch self {
        case .first: "first"
        case .unchanged: "unchanged"
        case .changed: "changed"
        case .needsScreenRecording: "needs-screen-recording"
        case .switchedOff: "switched-off"
        case .needsAccessibility: "needs-accessibility"
        case .waitingForName: "waiting-for-name"
        case .offBar: "off-bar"
        case .unreadable: "unreadable"
        }
    }
}

/// The pure part of a check (R2): where the item is in `reading`, and whether its frame lies wholly on a menu bar.
public enum IconCheck {
    public static func frame(
        of key: ItemKey, in reading: MenuBarReading, displays: [DisplayMetrics], menusEnd: Double? = nil
    ) -> ScreenRect? {
        guard let index = reading.identities.firstIndex(of: .stable(key)) else { return nil }
        let frame = reading.items[index].reading.frame
        guard frame.isFinite, frame.width > 0, frame.height > 0,
            MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: frame.minX + 1, y: frame.midY), displays: displays),
            MenuBarGeometry.menuBarContains(quartz: ScreenPoint(x: frame.maxX - 1, y: frame.midY), displays: displays),
            // Where a click finds no room, under the front app's menus or the main display's notch, macOS draws no
            // item: a picture there would show the menus or the notch.
            case .success = DelegatedClick.target(of: key, in: reading, displays: displays, menusEnd: menusEnd)
        else { return nil }
        return frame
    }
}
