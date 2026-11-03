import Foundation

/// The XPC contract between NookBar and NookBarScanner, the service that runs Accessibility scans outside the app so
/// that a scan that hangs cannot freeze it.
@objc(NookBarScannerProtocol)
public protocol NookBarScannerProtocol {
    /// Replies with the service's version: `CFBundleShortVersionString (CFBundleVersion)`.
    func version(withReply reply: @escaping @Sendable (String) -> Void)
}

public enum NookBarScannerService {
    /// The service's bundle identifier, which is also its XPC service name (ADR-WS-2026-10-22-002).
    public static let name = "com.lucasvu-labs.nookbar.NookBarScanner"

    /// The interface both ends of a connection use.
    public static func makeInterface() -> NSXPCInterface {
        NSXPCInterface(with: NookBarScannerProtocol.self)
    }
}
