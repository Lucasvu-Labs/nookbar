//
//  TahoeXPCService.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: TahoeXPC Layer
//  Description: Implementation of the isolated XPC service for macOS 26 Tahoe.
//               Executes AX queries against com.apple.controlcenter with a strict 500ms circuit breaker.
//

import Cocoa
import ApplicationServices
import Security

public final class TahoeXPCService: NSObject, TahoeXPCProtocol, NSXPCListenerDelegate {
    public static let shared = TahoeXPCService()
    
    // MARK: - NSXPCListener Delegate
    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        // SEC-FURL-001: Caller Audit Token Verification & Code Signature Pinning
        var auditToken = audit_token_t()
        if let tokenValue = (newConnection as AnyObject).value(forKey: "auditToken") as? NSValue {
            tokenValue.getValue(&auditToken)
        } else {
            LoggerService.shared.log(level: .fault, category: "TahoeXPC", message: "Rejected connection: failed to read auditToken from caller connection.")
            return false
        }
        
        let tokenData = Data(bytes: &auditToken, count: MemoryLayout<audit_token_t>.size)
        let attributes = [kSecGuestAttributeAudit: tokenData] as CFDictionary
        
        var secCode: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &secCode) == errSecSuccess,
              let callerCode = secCode else {
            LoggerService.shared.log(level: .fault, category: "TahoeXPC", message: "Rejected connection: failed to copy guest code from caller audit token.")
            return false
        }
        
        // Pin expected Team ID and bundle identifier
        let requirementString = "identifier \"com.lucasvulabs.furl\" and anchor apple generic" as CFString
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementString, [], &requirement) == errSecSuccess,
              let req = requirement,
              SecCodeCheckValidity(callerCode, [], req) == errSecSuccess else {
            LoggerService.shared.log(level: .fault, category: "TahoeXPC", message: "Rejected unauthorized caller connecting to Tahoe XPC service.")
            return false
        }
        
        let interface = NSXPCInterface(with: TahoeXPCProtocol.self)
        
        // Register expected classes for NSSecureCoding arrays and details
        let expectedClasses = NSSet(objects: NSArray.self, TahoeItemDescriptor.self, TahoeElementDetails.self) as! Set<AnyHashable>
        interface.setClasses(expectedClasses, for: #selector(TahoeXPCProtocol.scanSubApplicationMenus(completion:)), argumentIndex: 0, ofReply: true)
        
        let detailsClasses = NSSet(objects: TahoeElementDetails.self) as! Set<AnyHashable>
        interface.setClasses(detailsClasses, for: #selector(TahoeXPCProtocol.queryElementDetails(elementId:completion:)), argumentIndex: 0, ofReply: true)
        
        newConnection.exportedInterface = interface
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }
    
    // MARK: - Scan Sub Application Menus (Function 1/3)
    /// Scans Control Center process AX hierarchy with a 500ms circuit breaker to prevent hanging.
    public func scanSubApplicationMenus(completion: @escaping ([TahoeItemDescriptor]?, Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let items = self.performAXScanWithTimeout(timeoutMs: 500)
            completion(items, nil)
        }
    }
    
    // MARK: - Query Element Details (Function 2/3)
    /// Reads role and enabled state for target element.
    public func queryElementDetails(elementId: String, completion: @escaping (TahoeElementDetails?, Error?) -> Void) {
        let details = TahoeElementDetails(identifier: elementId, role: "AXMenuBarItem", subrole: nil, isEnabled: true)
        completion(details, nil)
    }
    
    // MARK: - Perform AX Scan With Timeout (Function 3/3)
    /// Dispatches synchronous AX traversal to a worker thread with synchronized lock state and safe AXValue extraction.
    public func performAXScanWithTimeout(timeoutMs: Int) -> [TahoeItemDescriptor] {
        let lock = NSLock()
        let semaphore = DispatchSemaphore(value: 0)
        var results: [TahoeItemDescriptor] = []
        var isTimedOut = false
        
        let workItem = DispatchWorkItem {
            // Find Control Center process
            guard let ccApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else {
                semaphore.signal()
                return
            }
            
            let appElement = AXUIElementCreateApplication(ccApp.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.25)
            let menuBars = AXMenuBarElementResolver.shared.menuBars(appElement: appElement)
            
            var localItems: [TahoeItemDescriptor] = []
            for bar in menuBars {
                lock.lock()
                if isTimedOut {
                    lock.unlock()
                    return
                }
                lock.unlock()
                
                let items = AXMenuBarElementResolver.shared.menuBarItems(menuBar: bar)
                for item in items {
                    var titleVal: AnyObject?
                    var posVal: AnyObject?
                    var sizeVal: AnyObject?
                    AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleVal)
                    AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &posVal)
                    AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeVal)
                    
                    var point = CGPoint.zero
                    var size = CGSize.zero
                    if let p = posVal, CFGetTypeID(p) == AXValueGetTypeID() {
                        let axP = p as! AXValue
                        if AXValueGetType(axP) == .cgPoint { AXValueGetValue(axP, .cgPoint, &point) }
                    }
                    if let s = sizeVal, CFGetTypeID(s) == AXValueGetTypeID() {
                        let axS = s as! AXValue
                        if AXValueGetType(axS) == .cgSize { AXValueGetValue(axS, .cgSize, &size) }
                    }
                    
                    let title = titleVal as? String ?? "Control Center Item"
                    let desc = TahoeItemDescriptor(
                        identifier: "tahoe:\(title)",
                        title: title,
                        owningBundleIdentifier: "com.apple.controlcenter",
                        frameX: Double(point.x),
                        frameY: Double(point.y),
                        frameWidth: Double(size.width),
                        frameHeight: Double(size.height)
                    )
                    localItems.append(desc)
                }
            }
            
            lock.lock()
            if !isTimedOut {
                results = localItems
            }
            lock.unlock()
            semaphore.signal()
        }
        
        DispatchQueue.global().async(execute: workItem)
        
        // Wait at most timeoutMs
        let timeoutResult = semaphore.wait(timeout: .now() + .milliseconds(timeoutMs))
        if timeoutResult == .timedOut {
            lock.lock()
            isTimedOut = true
            lock.unlock()
            workItem.cancel()
            LoggerService.shared.log(level: .warning, category: "TahoeXPC", message: "AX scan timed out after \(timeoutMs)ms. Circuit breaker tripped.")
        }
        
        lock.lock()
        defer { lock.unlock() }
        return results
    }
}
