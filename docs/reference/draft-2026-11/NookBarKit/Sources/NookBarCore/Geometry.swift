import CoreGraphics
import Foundation

/// A display as the rules see it. Frames are in Cocoa coordinates: origin at the bottom left of the main display,
/// y up. Accessibility and the window server use Quartz coordinates: origin at the top left of the main display,
/// y down.
public struct ScreenGeometry: Sendable, Equatable {
    public let frame: CGRect
    public let visibleFrame: CGRect
    /// The top safe-area inset, non-zero on displays with a notch.
    public let safeAreaTop: CGFloat
    /// The menu bar areas left and right of the notch (`auxiliaryTopLeftArea` and `auxiliaryTopRightArea`).
    public let auxiliaryLeft: CGRect?
    public let auxiliaryRight: CGRect?
    /// Height of the main display, the reference for converting between the two coordinate systems.
    public let mainDisplayHeight: CGFloat

    public init(
        frame: CGRect, visibleFrame: CGRect, safeAreaTop: CGFloat = 0, auxiliaryLeft: CGRect? = nil,
        auxiliaryRight: CGRect? = nil, mainDisplayHeight: CGFloat
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryLeft = auxiliaryLeft
        self.auxiliaryRight = auxiliaryRight
        self.mainDisplayHeight = mainDisplayHeight
    }

    /// 24 points on most displays, more on displays with a notch.
    public var menuBarHeight: CGFloat {
        if safeAreaTop > 0 { return safeAreaTop }
        let difference = frame.maxY - visibleFrame.maxY
        if difference > 0 { return difference }
        if let auxiliaryLeft, auxiliaryLeft.height > 0 { return auxiliaryLeft.height }
        return 24
    }

    public var quartzFrame: CGRect {
        Geometry.quartzRect(fromCocoa: frame, mainDisplayHeight: mainDisplayHeight)
    }

    /// The menu bar strip in Quartz coordinates.
    public var quartzMenuBar: CGRect {
        let screen = quartzFrame
        return CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: menuBarHeight)
    }

    /// The notch's horizontal span in global x, between the two auxiliary areas.
    public var notchSpan: ClosedRange<CGFloat>? {
        guard let auxiliaryLeft, let auxiliaryRight, auxiliaryLeft.width > 0, auxiliaryRight.width > 0 else {
            return nil
        }
        let left = frame.minX + auxiliaryLeft.width
        let right = frame.maxX - auxiliaryRight.width
        return left < right ? left...right : nil
    }
}

public enum Geometry {
    /// Flips a rect between Cocoa and Quartz coordinates: y' = H(main) − y − height. The flip is its own inverse.
    public static func quartzRect(fromCocoa rect: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainDisplayHeight - rect.minY - rect.height, width: rect.width, height: rect.height)
    }

    public static func cocoaRect(fromQuartz rect: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        quartzRect(fromCocoa: rect, mainDisplayHeight: mainDisplayHeight)
    }

    public static func quartzPoint(fromCocoa point: CGPoint, mainDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: mainDisplayHeight - point.y)
    }

    /// Area of the intersection over area of the union, 0 for rects that do not overlap.
    public static func intersectionOverUnion(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let overlap = first.intersection(second)
        guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { return 0 }
        let overlapArea = overlap.width * overlap.height
        let unionArea = first.width * first.height + second.width * second.height - overlapArea
        return unionArea > 0 ? overlapArea / unionArea : 0
    }
}

/// Room in a menu bar for status items, between the frontmost app's menus (or the notch) and the screen's edge.
public struct MenuBarSpace: Sendable, Equatable {
    public let screen: ScreenGeometry
    /// Global x where the frontmost app's menus end.
    public let appMenuRightEdge: CGFloat
    /// Breathing room kept right of the app's menus.
    public static let menuGap: CGFloat = 24

    public init(screen: ScreenGeometry, appMenuRightEdge: CGFloat) {
        self.screen = screen
        self.appMenuRightEdge = appMenuRightEdge
    }

    /// Width status items can use. Items left of the notch would be covered by it, so the notch's right edge is
    /// a limit too.
    public var availableWidth: CGFloat {
        var leftLimit = appMenuRightEdge + Self.menuGap
        if let notch = screen.notchSpan { leftLimit = max(leftLimit, notch.upperBound) }
        return max(0, screen.frame.maxX - leftLimit)
    }

    public func fits(width: CGFloat) -> Bool {
        width <= availableWidth
    }

    /// Items, right to left as they sit in the menu bar, that do not fit; the rest stay.
    public func overflowing(_ items: [MenuBarItem], spacing: CGFloat) -> [MenuBarItem] {
        var used: CGFloat = 0
        var overflow: [MenuBarItem] = []
        for item in items.sorted(by: { $0.frame.minX > $1.frame.minX }) {
            used += item.frame.width + (used > 0 ? spacing : 0)
            if used > availableWidth { overflow.append(item) }
        }
        return overflow
    }
}
