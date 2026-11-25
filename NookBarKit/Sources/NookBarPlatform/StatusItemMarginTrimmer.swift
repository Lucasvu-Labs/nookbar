import AppKit
import NookBarCore
import ObjectiveC.runtime

/// The one shipped place that calls `-[NSStatusItem _setInternalItemPadding:]` (`HIDE-21`, `SPEC-FURL-2026-11-24-005`,
/// `ADR-FURL-2026-11-25-001`): trims AppKit's 16 pt outer margin off NookBar's five zone control items while their zone
/// shows, and restores 0 pt internal padding (16 pt outer margin) when collapsed or arranging.
@MainActor
public struct StatusItemMarginTrimmer: ControlMarginTrimming {
    /// Any internal padding at or above `NSSystemStatusBar.contentPadding` clamps `externalItemContentPadding` to 0 pt
    /// inside `-[NSStatusItem _adjustLength]` (`max(0, contentPadding - _internalItemPadding)`).
    public static let trimmedInternalPadding: CGFloat = 64.0

    private let targetClass: AnyClass
    private let selector: Selector
    private let setter: (@convention(c) (AnyObject, Selector, CGFloat) -> Void)?

    public var isAvailable: Bool { setter != nil }

    public init(targetClass: AnyClass = NSStatusItem.self) {
        self.targetClass = targetClass
        let sel = sel_registerName("_setInternalItemPadding:")
        selector = sel
        guard class_respondsToSelector(targetClass, sel),
            let method = class_getInstanceMethod(targetClass, sel),
            let rawEncoding = method_getTypeEncoding(method),
            String(String(cString: rawEncoding).filter { !$0.isNumber }) == "v@:d"
        else {
            setter = nil
            return
        }
        setter = unsafeBitCast(
            method_getImplementation(method),
            to: (@convention(c) (AnyObject, Selector, CGFloat) -> Void).self)
    }

    @discardableResult
    public func setTrimmed(_ trimmed: Bool, on item: AnyObject) -> Bool {
        guard let setter, (item as? NSObject)?.isKind(of: targetClass) == true else { return false }
        setter(item, selector, trimmed ? Self.trimmedInternalPadding : 0.0)
        return true
    }
}
