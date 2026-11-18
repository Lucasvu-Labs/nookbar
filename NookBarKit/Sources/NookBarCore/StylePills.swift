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
    /// wholly on the overlay's bar (or projects cleanly onto a secondary display when Accessibility reports items only on
    /// another display), a rect 2 pt wider on each side and 2 pt short of the bar at its top and bottom, measured from
    /// the overlay's top-left corner. `overlay` is in AppKit's coordinates, as the window is placed; `main` is the
    /// display with the menu bar, whose top is the coordinates' origin for events.
    public static func pills(
        frames: [ScreenRect], overlay: ScreenRect, barHeight: Double, main: DisplayMetrics,
        display: DisplayMetrics? = nil, displays: [DisplayMetrics] = []
    ) -> [ScreenRect] {
        resolvedFrames(
            frames, on: display, main: main, displays: displays, overlay: overlay, barHeight: barHeight,
            allowPreNotchProjection: false
        )
        .map { frame in
            ScreenRect(
                x: frame.minX - overlay.minX - pillMargin, y: pillMargin, width: frame.width + 2 * pillMargin,
                height: max(barHeight - 2 * pillMargin, 0))
        }
    }

    public static let splitMenuPadding = 8.0
    public static let splitDefaultMenuEnd = 260.0
    public static let splitMinGap = 12.0
    public static let splitNotchClearance = 4.0
    /// Notched displays indent the Apple menu farther from the rounded bezel and use slightly looser bar spacing than
    /// flat external displays when Accessibility reads `menusEnd` on a non-notched screen (`Spec V2` R2).
    public static let splitNotchMenuScale = 1.12
    public static let splitNotchMenuInset = 14.0

    /// Floating full-bar capsule inset by `horizontalInset` and `verticalInset` inside `overlay`; nil when both insets
    /// are zero (`SPEC-FURL-2026-11-18-002` R2).
    public static func floatingBar(
        overlay: ScreenRect, barHeight: Double, horizontalInset: Double, verticalInset: Double
    ) -> [ScreenRect]? {
        let hInset = MenuBarStyle.clamped(horizontalInset, to: MenuBarStyle.horizontalInsets)
        let vInset = MenuBarStyle.clamped(verticalInset, to: MenuBarStyle.verticalInsets)
        guard hInset > 0 || vInset > 0 else { return nil }
        let width = max(overlay.width - 2 * hInset, 0)
        let height = max(barHeight - 2 * vInset, 0)
        guard width > 0, height > 0 else { return [] }
        return [ScreenRect(x: hInset, y: vInset, width: width, height: height)]
    }

    /// Split Menu Bar capsules (`SPEC-FURL-2026-11-18-002` R2): left capsule around Apple logo + frontmost app menus,
    /// right capsule around visible status items on `overlay`, avoiding any notch in local overlay coordinates and
    /// merging into one capsule on non-notched displays when the gap is smaller than `splitMinGap`.
    public static func splitCapsules(
        frames: [ScreenRect], menusEnd: Double?, overlay: ScreenRect, barHeight: Double,
        display: DisplayMetrics, main: DisplayMetrics, displays: [DisplayMetrics] = [],
        horizontalInset: Double = 0, verticalInset: Double = 0
    ) -> [ScreenRect] {
        let hInset = MenuBarStyle.clamped(horizontalInset, to: MenuBarStyle.horizontalInsets)
        let vInset = MenuBarStyle.clamped(verticalInset, to: MenuBarStyle.verticalInsets)
        let height = max(barHeight - 2 * vInset, 0)
        guard height > 0, overlay.width > 2 * hInset else { return [] }
        let notch = MenuBarGeometry.notchSpan(of: display)
        let candidates = displays.isEmpty ? [main, display] : displays

        func adjustedLeftEnd(_ localEnd: Double, from source: DisplayMetrics) -> Double {
            let scaled =
                if notch != nil, source.frame != display.frame, MenuBarGeometry.notchSpan(of: source) == nil {
                    localEnd * splitNotchMenuScale + splitNotchMenuInset
                } else {
                    localEnd
                }
            return scaled + splitMenuPadding
        }

        let leftStart = hInset
        let rawLeftEnd: Double = {
            guard let menusEnd, menusEnd.isFinite else { return splitDefaultMenuEnd }
            if let source = candidates.first(where: { menusEnd > $0.frame.minX && menusEnd <= $0.frame.maxX }) {
                return adjustedLeftEnd(max(menusEnd - source.frame.minX, 0), from: source)
            }
            if menusEnd > main.frame.minX {
                let localEnd =
                    display.frame == main.frame ? (menusEnd - overlay.minX) : max(menusEnd - main.frame.minX, 0)
                return adjustedLeftEnd(localEnd, from: main)
            }
            return splitDefaultMenuEnd
        }()
        let maxLeftEnd: Double = {
            if let notch {
                return min((notch.lowerBound - overlay.minX) - splitNotchClearance, overlay.width - hInset)
            }
            return overlay.width - hInset
        }()
        let leftEnd = min(max(rawLeftEnd, leftStart), maxLeftEnd)

        let onBar = resolvedFrames(
            frames, on: display, main: main, displays: candidates, overlay: overlay, barHeight: barHeight,
            allowPreNotchProjection: true)
        let rightEnd = overlay.width - hInset
        guard let minItemX = onBar.map(\.minX).min() else {
            return leftEnd > leftStart
                ? [ScreenRect(x: leftStart, y: vInset, width: leftEnd - leftStart, height: height)]
                : []
        }

        let rawRightStart = (minItemX - overlay.minX) - splitMenuPadding
        let rightStart: Double
        if let notch {
            let minRightStart = max((notch.upperBound - overlay.minX) + splitNotchClearance, hInset)
            rightStart = max(rawRightStart, minRightStart)
        } else {
            rightStart = max(rawRightStart, hInset)
            if rightStart - leftEnd < splitMinGap {
                return rightEnd > leftStart
                    ? [ScreenRect(x: leftStart, y: vInset, width: rightEnd - leftStart, height: height)]
                    : []
            }
        }

        var capsules: [ScreenRect] = []
        if leftEnd > leftStart {
            capsules.append(ScreenRect(x: leftStart, y: vInset, width: leftEnd - leftStart, height: height))
        }
        if rightEnd > rightStart {
            capsules.append(ScreenRect(x: rightStart, y: vInset, width: rightEnd - rightStart, height: height))
        }
        return capsules
    }

    /// Items visible directly on `overlay`; on secondary displays where Accessibility reports no direct items, projects
    /// valid on-screen items from their holding display relative to each display's right edge (`NotchCheck.span`).
    private static func resolvedFrames(
        _ frames: [ScreenRect], on display: DisplayMetrics?, main: DisplayMetrics, displays: [DisplayMetrics],
        overlay: ScreenRect, barHeight: Double, allowPreNotchProjection: Bool
    ) -> [ScreenRect] {
        let top = main.frame.maxY - (overlay.y + overlay.height)
        let direct = frames.filter { frame in
            frame.isFinite && frame.width > 0 && frame.minX >= overlay.minX && frame.maxX <= overlay.maxX
                && frame.midY >= top && frame.midY <= top + barHeight
        }
        guard direct.isEmpty, let display, display.frame != main.frame else { return direct }
        let candidates = displays.isEmpty ? [main, display] : displays
        let notch = MenuBarGeometry.notchSpan(of: display)
        return frames.compactMap { frame in
            guard frame.isFinite, frame.width > 0 else { return nil }
            guard let holder = MenuBarGeometry.display(holding: frame, in: candidates), holder.frame != display.frame
            else { return nil }
            let span = NotchCheck.span(of: frame, from: holder, on: display)
            guard span.lowerBound >= overlay.minX, span.upperBound <= overlay.maxX else { return nil }
            if !allowPreNotchProjection, let notch, span.lowerBound < notch.upperBound {
                return nil
            }
            return ScreenRect(x: span.lowerBound, y: top, width: frame.width, height: min(frame.height, barHeight))
        }
    }
}
