import Foundation

/// The XPC contract between NookBar and NookBarScanner, the service that runs Accessibility scans outside the app so
/// that a scan that hangs cannot freeze it (SCAN-01, ADR-FURL-2026-11-10-003).
@objc(NookBarScannerProtocol)
public protocol NookBarScannerProtocol {
    /// Replies with the service's version: `CFBundleShortVersionString (CFBundleVersion)`.
    func version(withReply reply: @escaping @Sendable (String) -> Void)

    /// Reads the extras menu bar of each app the request names, read-only, and replies within about 600 ms: the
    /// service reads its own trust first, sets a 100 ms messaging timeout on every element and starts no read after
    /// 500 ms (SCAN-02, SCAN-04, SCAN-06).
    func scan(_ request: ScanRequest, withReply reply: @escaping @Sendable (ScanReply) -> Void)

    /// Reads the right edge of the menus of the app with `processIdentifier`, read-only, and replies whether the
    /// service was trusted and that edge in the coordinates of events, or NaN when the app shows no menu or the read
    /// failed (HIDE-06, R8). The service reads its own trust first, as for a scan (ADR-FURL-2026-11-09-001 extends
    /// the scanner's contract with this read).
    func menusEnd(ofProcess processIdentifier: Int32, withReply reply: @escaping @Sendable (Bool, Double) -> Void)

    /// Presses, once, the item of the extras menu bar of the app with `processIdentifier` that has `identifier`, or,
    /// without one, `title` and `description`, and replies with a `PressCode`'s wire value (BAR-15; the one action
    /// ADR-FURL-2026-11-10-003 allows). The service reads its own trust first,
    /// presses nothing when no element or several match, and gives the press a 2 s messaging timeout.
    func press(
        processIdentifier: Int32, identifier: String?, title: String?, description: String?,
        withReply reply: @escaping @Sendable (Int32) -> Void)
}

public enum NookBarScannerService {
    /// The service's bundle identifier, which is also its XPC service name (ADR-WS-2026-10-22-002).
    public static let name = "com.lucasvu-labs.nookbar.NookBarScanner"

    /// What the app requires of the process at the other end of its connection (SCAN-07): the service's identifier
    /// alone, since every build is ad hoc or signed with this Mac's own identity until a Developer ID team signs
    /// NookBar.
    public static let codeSigningRequirement = "identifier \"\(name)\""

    /// The interface both ends of a connection use, with the classes each argument of a scan may hold.
    public static func makeInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: NookBarScannerProtocol.self)
        let scan = #selector(NookBarScannerProtocol.scan(_:withReply:))
        interface.setClasses(
            allowed([ScanRequest.self, NSArray.self, NSNumber.self]), for: scan, argumentIndex: 0, ofReply: false)
        interface.setClasses(
            allowed([
                ScanReply.self, ScannedApp.self, ScannedElement.self, NSArray.self, NSString.self, NSNumber.self,
            ]), for: scan, argumentIndex: 0, ofReply: true)
        return interface
    }

    /// The classes a decoder may create for one argument (SCAN-04). An empty set, which bridging never gives, would
    /// make every reply fail to decode, so the app would see the scanner as not answering, never a wrong reading.
    private static func allowed(_ classes: [AnyClass]) -> Set<AnyHashable> {
        (NSSet(array: classes) as? Set<AnyHashable>) ?? []
    }
}
