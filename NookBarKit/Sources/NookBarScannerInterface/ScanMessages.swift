import Foundation

/// The caps of a scan's reply (SCAN-04): both ends apply them, NookBarScanner as it reads and the app as it decodes.
public enum ScanLimits {
    /// The most elements one reply holds, across every app.
    public static let maximumElements = 512
    /// The most characters a string of an element keeps.
    public static let maximumCharacters = 256

    /// `text` cut to `maximumCharacters`; nil stays nil, and an empty string becomes nil, since it names nothing.
    public static func cut(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text.count > maximumCharacters ? String(text.prefix(maximumCharacters)) : text
    }
}

/// Where an element is, in screen points from the top left of the main display, as Accessibility reports it.
public struct ElementFrame: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var isFinite: Bool { [x, y, width, height].allSatisfy(\.isFinite) }
}

/// What NookBarScanner found for one app (SCAN-04), as the reply carries it.
public enum ScannerOutcome: Int, CaseIterable, Sendable {
    case read = 0
    case noExtrasBar = 1
    case timedOut = 2
    case notTrusted = 3
    case refused = 4
    case notReached = 5
    case failed = 6
}

/// The apps NookBar asks NookBarScanner to read, by process ID, in the order to read them.
@objc(NookBarScanRequest)
public final class ScanRequest: NSObject, NSSecureCoding, Sendable {
    public static var supportsSecureCoding: Bool { true }

    public let processIdentifiers: [Int32]

    public init(processIdentifiers: [Int32]) {
        self.processIdentifiers = processIdentifiers
    }

    public func encode(with coder: NSCoder) {
        coder.encode(processIdentifiers.map { NSNumber(value: $0) } as NSArray, forKey: "processIdentifiers")
    }

    public required init?(coder: NSCoder) {
        guard let numbers = coder.decodeArrayOfObjects(ofClass: NSNumber.self, forKey: "processIdentifiers") else {
            return nil
        }
        processIdentifiers = numbers.map(\.int32Value)
    }
}

/// One element of an app's extras menu bar: what Accessibility reports for it, strings cut to `ScanLimits`.
@objc(NookBarScannedElement)
public final class ScannedElement: NSObject, NSSecureCoding, Sendable {
    public static var supportsSecureCoding: Bool { true }

    public let identifier: String?
    public let title: String?
    /// `AXDescription`; `description` is NSObject's.
    public let itemDescription: String?
    /// Nil when Accessibility gave no position or size, or a number that is not finite.
    public let frame: ElementFrame?

    public init(identifier: String?, title: String?, itemDescription: String?, frame: ElementFrame?) {
        self.identifier = ScanLimits.cut(identifier)
        self.title = ScanLimits.cut(title)
        self.itemDescription = ScanLimits.cut(itemDescription)
        self.frame = frame?.isFinite == true ? frame : nil
    }

    public func encode(with coder: NSCoder) {
        coder.encode(identifier as NSString?, forKey: "identifier")
        coder.encode(title as NSString?, forKey: "title")
        coder.encode(itemDescription as NSString?, forKey: "description")
        coder.encode(frame != nil, forKey: "hasFrame")
        if let frame {
            coder.encode(frame.x, forKey: "x")
            coder.encode(frame.y, forKey: "y")
            coder.encode(frame.width, forKey: "width")
            coder.encode(frame.height, forKey: "height")
        }
    }

    public required convenience init?(coder: NSCoder) {
        let frame =
            coder.decodeBool(forKey: "hasFrame")
            ? ElementFrame(
                x: coder.decodeDouble(forKey: "x"), y: coder.decodeDouble(forKey: "y"),
                width: coder.decodeDouble(forKey: "width"), height: coder.decodeDouble(forKey: "height"))
            : nil
        self.init(
            identifier: coder.decodeObject(of: NSString.self, forKey: "identifier") as String?,
            title: coder.decodeObject(of: NSString.self, forKey: "title") as String?,
            itemDescription: coder.decodeObject(of: NSString.self, forKey: "description") as String?,
            frame: frame)
    }
}

/// One app of a scan: its process ID, what NookBarScanner found, and the elements of its extras menu bar.
@objc(NookBarScannedApp)
public final class ScannedApp: NSObject, NSSecureCoding, Sendable {
    public static var supportsSecureCoding: Bool { true }

    public let processIdentifier: Int32
    public let outcome: ScannerOutcome
    public let elements: [ScannedElement]

    public init(processIdentifier: Int32, outcome: ScannerOutcome, elements: [ScannedElement] = []) {
        self.processIdentifier = processIdentifier
        self.outcome = outcome
        self.elements = elements
    }

    public func encode(with coder: NSCoder) {
        coder.encode(processIdentifier, forKey: "processIdentifier")
        coder.encode(outcome.rawValue, forKey: "outcome")
        coder.encode(elements as NSArray, forKey: "elements")
    }

    /// An outcome this build does not know reads as `failed`.
    public required convenience init?(coder: NSCoder) {
        guard let elements = coder.decodeArrayOfObjects(ofClass: ScannedElement.self, forKey: "elements") else {
            return nil
        }
        self.init(
            processIdentifier: coder.decodeInt32(forKey: "processIdentifier"),
            outcome: ScannerOutcome(rawValue: coder.decodeInteger(forKey: "outcome")) ?? .failed,
            elements: elements)
    }
}

/// NookBarScanner's answer to one scan (SCAN-04): whether it was trusted for Accessibility, every app asked about with
/// its outcome, and the elements it read, at most `ScanLimits.maximumElements` in all.
@objc(NookBarScanReply)
public final class ScanReply: NSObject, NSSecureCoding, Sendable {
    public static var supportsSecureCoding: Bool { true }

    public let trusted: Bool
    public let apps: [ScannedApp]
    /// Elements left out because the reply was full.
    public let droppedElements: Int

    /// Keeps the first `ScanLimits.maximumElements` elements across `apps`, counting the rest as dropped.
    public init(trusted: Bool, apps: [ScannedApp], droppedElements: Int = 0) {
        var room = ScanLimits.maximumElements
        var dropped = max(droppedElements, 0)
        self.trusted = trusted
        self.apps = apps.map { app in
            guard app.elements.count > room else {
                room -= app.elements.count
                return app
            }
            dropped += app.elements.count - room
            let kept = Array(app.elements.prefix(room))
            room = 0
            return ScannedApp(processIdentifier: app.processIdentifier, outcome: app.outcome, elements: kept)
        }
        self.droppedElements = dropped
    }

    public func encode(with coder: NSCoder) {
        coder.encode(trusted, forKey: "trusted")
        coder.encode(apps as NSArray, forKey: "apps")
        coder.encode(droppedElements, forKey: "droppedElements")
    }

    public required convenience init?(coder: NSCoder) {
        guard let apps = coder.decodeArrayOfObjects(ofClass: ScannedApp.self, forKey: "apps") else { return nil }
        self.init(
            trusted: coder.decodeBool(forKey: "trusted"), apps: apps,
            droppedElements: coder.decodeInteger(forKey: "droppedElements"))
    }
}
