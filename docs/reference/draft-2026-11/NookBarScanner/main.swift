import Foundation
import NookBarScannerInterface
import os

// FurlScanner runs Accessibility scans out of the app's process, so a hung app or a slow scan cannot freeze
// Furl itself (spec section 4.3). launchd only lets the app that embeds this service connect to it, and the
// service answers within its 500 ms budget whatever the apps it reads are doing.

let log = Logger(subsystem: "com.lucasvu-labs.nookbar", category: "scanner")

final class MenuBarScanner: NSObject, FurlScannerProtocol {
    func serviceVersion(withReply reply: @escaping @Sendable (String) -> Void) {
        reply(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")
    }

    func scanMenuBarItems(processIDs: [NSNumber], withReply reply: @escaping @Sendable ([FurlScannedElement]) -> Void) {
        let started = ContinuousClock.now
        let elements = MenuBarElementReader.elements(
            of: processIDs.map(\.int32Value), until: started + FurlScannerService.scanBudget)
        let elapsed = ContinuousClock.now - started
        log.debug("Scanned \(processIDs.count) apps, \(elements.count) items in \(elapsed, privacy: .public)")
        reply(elements)
    }
}

final class ScannerListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = FurlScannerService.makeInterface()
        connection.exportedObject = MenuBarScanner()
        connection.resume()
        return true
    }
}

let delegate = ScannerListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
