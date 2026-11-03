import Foundation
import NookBarScannerInterface

/// NookBarScanner answers NookBar over XPC from its own process, so that Accessibility scans that hang cannot freeze
/// the app. For now it only reports its version.
final class ScannerService: NSObject, NookBarScannerProtocol {
    func version(withReply reply: @escaping @Sendable (String) -> Void) {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        reply("\(version) (\(build))")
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
