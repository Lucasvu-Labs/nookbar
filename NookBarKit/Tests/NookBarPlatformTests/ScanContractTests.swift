import Foundation
import NookBarScannerInterface
import Testing

/// An element encoded without the cap, as a service that ignored it would send it.
@objc(NookBarTestUncappedElement)
private final class UncappedElement: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let title: String

    init(title: String) {
        self.title = title
    }

    func encode(with coder: NSCoder) {
        coder.encode(title as NSString, forKey: "title")
        coder.encode(false, forKey: "hasFrame")
    }

    required init?(coder: NSCoder) { nil }
}

@objc(NookBarTestUncappedApp)
private final class UncappedApp: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let elements: [UncappedElement]

    init(elements: [UncappedElement]) {
        self.elements = elements
    }

    func encode(with coder: NSCoder) {
        coder.encode(Int32(4), forKey: "processIdentifier")
        coder.encode(ScannerOutcome.read.rawValue, forKey: "outcome")
        coder.encode(elements as NSArray, forKey: "elements")
    }

    required init?(coder: NSCoder) { nil }
}

@objc(NookBarTestUncappedReply)
private final class UncappedReply: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let apps: [UncappedApp]

    init(apps: [UncappedApp]) {
        self.apps = apps
    }

    func encode(with coder: NSCoder) {
        coder.encode(true, forKey: "trusted")
        coder.encode(apps as NSArray, forKey: "apps")
        coder.encode(0, forKey: "droppedElements")
    }

    required init?(coder: NSCoder) { nil }
}

/// An app encoded with any outcome code.
@objc(NookBarTestRawApp)
private final class RawApp: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    let outcome: Int

    init(outcome: Int) {
        self.outcome = outcome
    }

    func encode(with coder: NSCoder) {
        coder.encode(Int32(7), forKey: "processIdentifier")
        coder.encode(outcome, forKey: "outcome")
        coder.encode([] as NSArray, forKey: "elements")
    }

    required init?(coder: NSCoder) { nil }
}

/// The scan's messages as they cross XPC (SCAN-04, SCAN-07): secure coding with an allow-list, and the caps applied
/// again by the app as it decodes.
@Suite("Scan contract")
struct ScanContractTests {
    private static let allowed: [AnyClass] = [
        ScanReply.self, ScannedApp.self, ScannedElement.self, NSArray.self, NSString.self, NSNumber.self,
    ]

    private func roundTrip(_ root: NSObject, naming names: [(AnyClass, String)] = []) throws -> ScanReply? {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        for (type, name): (AnyClass, String) in names {
            archiver.setClassName(name, for: type)
        }
        archiver.encode(root, forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return try NSKeyedUnarchiver.unarchivedObject(ofClasses: Self.allowed, from: archiver.encodedData)
            as? ScanReply
    }

    @Test("a reply keeps its trust, apps, outcomes, elements and dropped count across secure coding")
    func roundTripsAReply() throws {
        let reply = ScanReply(
            trusted: true,
            apps: [
                ScannedApp(
                    processIdentifier: 501, outcome: .read,
                    elements: [
                        ScannedElement(
                            identifier: "com.lucasvu-labs.nookbar.icon", title: nil, itemDescription: "NookBar",
                            frame: ElementFrame(x: 2006, y: 3.5, width: 24, height: 24)),
                        ScannedElement(identifier: nil, title: "SB", itemDescription: nil, frame: nil),
                    ]),
                ScannedApp(processIdentifier: 502, outcome: .timedOut),
            ],
            droppedElements: 3)
        let decoded = try #require(try roundTrip(reply))
        #expect(decoded.trusted)
        #expect(decoded.droppedElements == 3)
        #expect(decoded.apps.map(\.processIdentifier) == [501, 502])
        #expect(decoded.apps.map(\.outcome) == [.read, .timedOut])
        let elements = try #require(decoded.apps.first?.elements)
        #expect(elements.map(\.identifier) == ["com.lucasvu-labs.nookbar.icon", nil])
        #expect(elements.map(\.title) == [nil, "SB"])
        #expect(elements.map(\.itemDescription) == ["NookBar", nil])
        #expect(elements.map(\.frame) == [ElementFrame(x: 2006, y: 3.5, width: 24, height: 24), nil])
    }

    @Test("the app cuts a reply that ignores the caps: 512 elements, 256 characters", .tags(.negative))
    func capsOnDecode() throws {
        let long = UncappedElement(title: String(repeating: "x", count: 1_000_000))
        let many = (0..<600).map { UncappedElement(title: "\($0)") }
        let reply = UncappedReply(apps: [UncappedApp(elements: [long]), UncappedApp(elements: many)])
        let decoded = try #require(
            try roundTrip(
                reply,
                naming: [
                    (UncappedReply.self, "NookBarScanReply"), (UncappedApp.self, "NookBarScannedApp"),
                    (UncappedElement.self, "NookBarScannedElement"),
                ]))
        #expect(decoded.apps.flatMap(\.elements).count == 512)
        #expect(decoded.droppedElements == 89)
        #expect(decoded.apps.first?.elements.first?.title?.count == 256)
    }

    @Test("an outcome this build does not know reads as failed")
    func unknownOutcome() throws {
        #expect(ScannerOutcome(rawValue: 99) == nil)
        let decoded = try #require(
            try NSKeyedUnarchiver.unarchivedObject(
                ofClasses: Self.allowed, from: archive(outcome: 99)) as? ScannedApp)
        #expect(decoded.outcome == .failed)
    }

    /// A ScannedApp archive whose outcome is `outcome`.
    private func archive(outcome: Int) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("NookBarScannedApp", for: RawApp.self)
        archiver.encode(RawApp(outcome: outcome), forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    @Test("a request keeps its process IDs in order")
    func roundTripsARequest() throws {
        let request = ScanRequest(processIdentifiers: [9, 3, 501])
        let data = try NSKeyedArchiver.archivedData(withRootObject: request, requiringSecureCoding: true)
        let decoded = try #require(
            try NSKeyedUnarchiver.unarchivedObject(
                ofClasses: [ScanRequest.self, NSArray.self, NSNumber.self], from: data)
                as? ScanRequest)
        #expect(decoded.processIdentifiers == [9, 3, 501])
    }

    @Test("the interface allows only the scan's own classes, and the app requires the service's identifier")
    func interface() {
        let interface = NookBarScannerService.makeInterface()
        let scan = #selector(NookBarScannerProtocol.scan(_:withReply:))
        let names = { (classes: Set<AnyHashable>) in Set(classes.map { String(describing: $0) }) }
        #expect(
            names(interface.classes(for: scan, argumentIndex: 0, ofReply: true)) == [
                "NookBarScanReply", "NookBarScannedApp", "NookBarScannedElement", "NSArray", "NSString", "NSNumber",
            ])
        #expect(
            names(interface.classes(for: scan, argumentIndex: 0, ofReply: false)) == [
                "NookBarScanRequest", "NSArray", "NSNumber",
            ])
        #expect(
            NookBarScannerService.codeSigningRequirement == "identifier \"com.lucasvu-labs.nookbar.NookBarScanner\"")
    }
}
