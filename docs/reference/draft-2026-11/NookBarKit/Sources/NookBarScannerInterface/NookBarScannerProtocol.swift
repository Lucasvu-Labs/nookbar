import ApplicationServices
import Foundation

/// The XPC contract between Furl and its FurlScanner service. NSXPCInterface needs an Objective-C protocol,
/// so arguments stay Foundation types or NSSecureCoding classes.
@objc(FurlScannerProtocol)
public protocol FurlScannerProtocol {
    /// Replies with the service's version, so the app can tell the service is alive and from the same build.
    func serviceVersion(withReply reply: @escaping @Sendable (String) -> Void)
    /// Reads the status items these apps publish through Accessibility. The service stops after 500 ms and replies
    /// with what it has, so one hung app never holds up the rest.
    func scanMenuBarItems(processIDs: [NSNumber], withReply reply: @escaping @Sendable ([FurlScannedElement]) -> Void)
}

public enum FurlScannerService {
    /// Bundle identifier of the XPC service embedded in Furl.app/Contents/XPCServices.
    public static let name = "com.lucasvu-labs.nookbar.NookBarScanner"
    /// How long the service scans before replying (spec section 4.3).
    public static let scanBudget: Duration = .milliseconds(500)

    public static func makeInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: FurlScannerProtocol.self)
        let classes = NSSet(array: [NSArray.self, FurlScannedElement.self, NSString.self])
        interface.setClasses(
            classes as? Set<AnyHashable> ?? [],
            for: #selector(FurlScannerProtocol.scanMenuBarItems(processIDs:withReply:)), argumentIndex: 0, ofReply: true
        )
        return interface
    }
}

/// One status item as an app publishes it through Accessibility. The frame is in global Quartz coordinates,
/// the same as the window server's.
@objc(FurlScannedElement)
public final class FurlScannedElement: NSObject, NSSecureCoding, Sendable {
    public let processID: Int32
    public let frame: CGRect
    public let title: String?
    /// The accessibility description, which many apps fill instead of a title.
    public let label: String?
    /// The accessibility identifier, stable across launches where the app sets one (Apple's items do).
    public let identifier: String?

    public init(processID: Int32, frame: CGRect, title: String?, label: String?, identifier: String?) {
        self.processID = processID
        self.frame = frame
        self.title = title
        self.label = label
        self.identifier = identifier
    }

    public static var supportsSecureCoding: Bool { true }

    public func encode(with coder: NSCoder) {
        coder.encode(processID, forKey: "pid")
        coder.encode(Double(frame.minX), forKey: "x")
        coder.encode(Double(frame.minY), forKey: "y")
        coder.encode(Double(frame.width), forKey: "w")
        coder.encode(Double(frame.height), forKey: "h")
        coder.encode(title, forKey: "title")
        coder.encode(label, forKey: "label")
        coder.encode(identifier, forKey: "identifier")
    }

    public init?(coder: NSCoder) {
        processID = coder.decodeInt32(forKey: "pid")
        frame = CGRect(
            x: coder.decodeDouble(forKey: "x"), y: coder.decodeDouble(forKey: "y"),
            width: coder.decodeDouble(forKey: "w"), height: coder.decodeDouble(forKey: "h"))
        title = coder.decodeObject(of: NSString.self, forKey: "title") as String?
        label = coder.decodeObject(of: NSString.self, forKey: "label") as String?
        identifier = coder.decodeObject(of: NSString.self, forKey: "identifier") as String?
    }
}

/// Reads apps' status items through Accessibility: each app's extras menu bar and its children. Every call to an
/// app is capped by a short messaging timeout, and the whole scan by `deadline`.
public enum MenuBarElementReader {
    public static let messagingTimeout: Float = 0.25

    public static func elements(of processIDs: [Int32], until deadline: ContinuousClock.Instant) -> [FurlScannedElement]
    {
        var found: [FurlScannedElement] = []
        for pid in processIDs {
            guard ContinuousClock.now < deadline else { break }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, messagingTimeout)
            guard let bar: AXUIElement = attribute(kAXExtrasMenuBarAttribute, of: app) else { continue }
            AXUIElementSetMessagingTimeout(bar, messagingTimeout)
            guard
                let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: bar)
                    ?? attribute("AXVisibleChildren", of: bar)
            else { continue }
            for child in children {
                guard ContinuousClock.now < deadline else { break }
                AXUIElementSetMessagingTimeout(child, messagingTimeout)
                guard let frame = frame(of: child) else { continue }
                // Since macOS 26 Control Center hosts other apps' items; the element still knows its own process.
                var owner = pid
                if AXUIElementGetPid(child, &owner) != .success { owner = pid }
                let label =
                    text(kAXDescriptionAttribute, of: child)
                    ?? text(kAXHelpAttribute, of: child)
                    ?? text(kAXValueAttribute, of: child)
                found.append(
                    FurlScannedElement(
                        processID: owner, frame: frame, title: text(kAXTitleAttribute, of: child),
                        label: label,
                        identifier: text(kAXIdentifierAttribute, of: child)))
            }
        }
        return found
    }

    public static func frame(of element: AXUIElement) -> CGRect? {
        guard let position: AXValue = attribute(kAXPositionAttribute, of: element),
            let size: AXValue = attribute(kAXSizeAttribute, of: element)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    static func text(_ name: String, of element: AXUIElement) -> String? {
        guard let value: String = attribute(name, of: element) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func attribute<T>(_ name: String, of element: AXUIElement) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success, let value else {
            return nil
        }
        // AXUIElement and AXValue are CF types, which Swift casts without checking, so the type ID decides.
        if T.self == AXUIElement.self {
            return CFGetTypeID(value) == AXUIElementGetTypeID() ? unsafeBitCast(value, to: T.self) : nil
        }
        if T.self == AXValue.self {
            return CFGetTypeID(value) == AXValueGetTypeID() ? unsafeBitCast(value, to: T.self) : nil
        }
        return value as? T
    }
}
