import Foundation
import NookBarScannerInterface
import NookBarScanning

/// NookBarScanner answers NookBar over XPC from its own process, so that Accessibility scans that hang cannot freeze
/// the app (SCAN-01). It reads other apps' extras menu bars and never acts on them.
final class ScannerService: NSObject, NookBarScannerProtocol {
    /// Scans run one at a time, whichever connection asks.
    private static let queue = DispatchQueue(label: "com.lucasvu-labs.nookbar.NookBarScanner.scan")

    func version(withReply reply: @escaping @Sendable (String) -> Void) {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        reply("\(version) (\(build))")
    }

    func scan(_ request: ScanRequest, withReply reply: @escaping @Sendable (ScanReply) -> Void) {
        let processIdentifiers = request.processIdentifiers
        Self.queue.async {
            reply(ExtrasBarScan(reader: SystemAccessibility()).scan(processIdentifiers))
        }
    }

    func menusEnd(ofProcess processIdentifier: Int32, withReply reply: @escaping @Sendable (Bool, Double) -> Void) {
        Self.queue.async {
            let read = AppMenusRead(reader: SystemAccessibility()).read(processIdentifier)
            reply(read.trusted, read.menusEnd ?? .nan)
        }
    }
}

/// Launchd lets only the app that embeds this service connect to it.
final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NookBarScannerService.makeInterface()
        connection.exportedObject = ScannerService()
        connection.resume()
        return true
    }
}

let delegate = ListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
