import ApplicationServices
import Foundation
import NookBarScannerInterface

/// Accessibility as NookBarScanner reads it (SCAN-01): the only code of NookBar's that calls Accessibility on another
/// app, linked by the NookBarScanner service alone (ADR-FURL-2026-11-08-001). Every element it hands out has the
/// 100 ms messaging timeout, and so does the process as a whole.
public struct SystemAccessibility: AccessibilityReading {
    private static let timeout = Float(ExtrasBarScan<SystemAccessibility>.messagingTimeout / .seconds(1))

    public init() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.timeout)
    }

    public func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<AXUIElement> {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, Self.timeout)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(application, kAXExtrasMenuBarAttribute as CFString, &value)
        guard error == .success else { return .error(error) }
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return .error(.noValue) }
        let bar = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(bar, Self.timeout)
        return .value(bar)
    }

    public func menuBar(of processIdentifier: Int32) -> AccessibilityAnswer<AXUIElement> {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, Self.timeout)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(application, kAXMenuBarAttribute as CFString, &value)
        guard error == .success else { return .error(error) }
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return .error(.noValue) }
        let bar = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(bar, Self.timeout)
        return .value(bar)
    }

    public func children(of bar: AXUIElement) -> AccessibilityAnswer<[AXUIElement]> {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &value)
        guard error == .success else { return .error(error) }
        let children = ((value as? [AnyObject]) ?? []).compactMap { child -> AXUIElement? in
            guard CFGetTypeID(child) == AXUIElementGetTypeID() else { return nil }
            let element = unsafeDowncast(child, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(element, Self.timeout)
            return element
        }
        return .value(children)
    }

    public func attributes(of element: AXUIElement) -> AccessibilityAnswer<ElementAttributes> {
        let names =
            [
                kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute,
                kAXSizeAttribute,
            ] as CFArray
        var values: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(element, names, AXCopyMultipleAttributeOptions(), &values)
        guard error == .success else { return .error(error) }
        // A missing attribute comes back as an AXValue holding its error, which reads as no value here.
        let list = (values as? [AnyObject]) ?? []
        func string(_ index: Int) -> String? {
            index < list.count ? list[index] as? String : nil
        }
        func point(_ index: Int) -> CGPoint? {
            guard index < list.count, CFGetTypeID(list[index]) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero
            return AXValueGetValue(unsafeDowncast(list[index], to: AXValue.self), .cgPoint, &point) ? point : nil
        }
        func size(_ index: Int) -> CGSize? {
            guard index < list.count, CFGetTypeID(list[index]) == AXValueGetTypeID() else { return nil }
            var size = CGSize.zero
            return AXValueGetValue(unsafeDowncast(list[index], to: AXValue.self), .cgSize, &size) ? size : nil
        }
        let frame = point(3).flatMap { origin in
            size(4).map { size in
                ElementFrame(
                    x: Double(origin.x), y: Double(origin.y), width: Double(size.width), height: Double(size.height))
            }
        }
        return .value(ElementAttributes(identifier: string(0), title: string(1), description: string(2), frame: frame))
    }
}
