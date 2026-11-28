import Foundation
import NookBarCore

/// What the icon-changed rules need (RULE-08; R2, D2 of slice 14): the composition root gives each one.
@MainActor
public struct IconCheckSource {
    /// Settings › Rules' Check Icon Changes, off by default.
    public var isOn: () -> Bool
    /// Screen Recording, read without a prompt.
    public var granted: () -> Bool
    /// Whether the main display's menu bar is on screen, as the window list shows it.
    public var menuBarShown: () -> Bool
    /// A reading of the bar now, through NookBarScanner.
    public var read: () async -> MenuBarReading?
    /// The right edge of the front app's menus, or nil when it is not known.
    public var menusEnd: () async -> Double?
    /// The displays, the main one first.
    public var displays: () -> [DisplayMetrics]
    /// The 64 grey levels of a frame, without NookBar's windows; nil when no picture could be taken.
    public var grays: (ScreenRect) async -> [UInt8]?

    public init(
        isOn: @escaping () -> Bool, granted: @escaping () -> Bool, menuBarShown: @escaping () -> Bool,
        read: @escaping () async -> MenuBarReading?, menusEnd: @escaping () async -> Double?,
        displays: @escaping () -> [DisplayMetrics], grays: @escaping (ScreenRect) async -> [UInt8]?
    ) {
        self.isOn = isOn
        self.granted = granted
        self.menuBarShown = menuBarShown
        self.read = read
        self.menusEnd = menusEnd
        self.displays = displays
        self.grays = grays
    }
}

extension IconCheckSource {
    /// One check of an icon-changed rule (R2): the bar is read first, and only an item wholly on it is captured; the
    /// first picture is kept to compare with; a change is more than `IconHash.threshold` bits from the last picture and
    /// from its complement.
    public func check(_ key: ItemKey, previous: IconHash?) async -> (outcome: IconCheckOutcome, hash: IconHash?) {
        // R2.e: the switch as settings.json has it now, so that nothing is read once it is off, as after a reset.
        guard isOn() else { return (.switchedOff, previous) }
        guard granted() else { return (.needsScreenRecording, previous) }
        // A menu bar that is not on screen, under a full-screen app or hidden, shows no item to picture.
        guard menuBarShown() else { return (.offBar, previous) }
        guard let reading = await read() else { return (.unreadable, previous) }
        guard reading.scan.trusted else { return (.needsAccessibility, previous) }
        let end = await menusEnd()
        guard let frame = IconCheck.frame(of: key, in: reading, displays: displays(), menusEnd: end) else {
            let named = reading.identities.contains(.stable(key))
            let waiting =
                !named
                && zip(reading.identities, reading.items).contains { identity, item in
                    switch identity {
                    case .temporary(let temporary): temporary.bundleIdentifier == key.bundleIdentifier
                    // On macOS 26 a Control Center or SystemUIServer item may be known only by its position.
                    case .system:
                        LockedItems.bundles.contains(key.bundleIdentifier)
                            && item.reading.bundleIdentifier == key.bundleIdentifier
                    case .stable, .own: false
                    }
                }
            return (waiting ? .waitingForName : .offBar, previous)
        }
        guard let grays = await grays(frame), let hash = IconHash(grays: grays) else { return (.unreadable, previous) }
        guard let previous else { return (.first, hash) }
        return (IconHash.changed(from: previous, to: hash) ? .changed : .unchanged, hash)
    }
}
