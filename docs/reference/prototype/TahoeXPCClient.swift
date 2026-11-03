//
//  TahoeXPCClient.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: TahoeXPC Layer
//  Description: Client wrapper managing the NSXPCConnection to FurlTahoeService.
//               Handles automatic reconnection, error handling, NSSecureCoding classes,
//               and a strict 600ms client-side timeout watchdog.
//

import Cocoa

public final class TahoeXPCClient {
    public static let shared = TahoeXPCClient()
    
    private var connection: NSXPCConnection?
    private let serviceName = "com.lucasvulabs.furl.tahoeservice"
    
    private init() {}
    
    // MARK: - Get Service Connection (Function 1/3)
    /// Lazily establishes or returns active NSXPCConnection configured with NSSecureCoding interfaces.
    public func getService() throws -> TahoeXPCProtocol {
        if let existing = connection {
            guard let proxy = existing.remoteObjectProxyWithErrorHandler({ error in
                LoggerService.shared.log(level: .error, category: "TahoeClient", message: "XPC error: \(error.localizedDescription)")
            }) as? TahoeXPCProtocol else {
                throw NSError(domain: "TahoeClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid XPC proxy."])
            }
            return proxy
        }
        
        let newConnection = NSXPCConnection(serviceName: serviceName)
        let interface = NSXPCInterface(with: TahoeXPCProtocol.self)
        
        let expectedClasses = NSSet(objects: NSArray.self, TahoeItemDescriptor.self, TahoeElementDetails.self) as! Set<AnyHashable>
        interface.setClasses(expectedClasses, for: #selector(TahoeXPCProtocol.scanSubApplicationMenus(completion:)), argumentIndex: 0, ofReply: true)
        
        newConnection.remoteObjectInterface = interface
        
        newConnection.interruptionHandler = { [weak self] in
            LoggerService.shared.log(level: .warning, category: "TahoeClient", message: "Tahoe XPC connection interrupted.")
            self?.resetControlCenterSession()
        }
        
        newConnection.invalidationHandler = { [weak self] in
            LoggerService.shared.log(level: .warning, category: "TahoeClient", message: "Tahoe XPC connection invalidated.")
            self?.resetControlCenterSession()
        }
        
        newConnection.resume()
        self.connection = newConnection
        
        guard let proxy = newConnection.remoteObjectProxyWithErrorHandler({ error in
            LoggerService.shared.log(level: .error, category: "TahoeClient", message: "XPC remote error: \(error.localizedDescription)")
        }) as? TahoeXPCProtocol else {
            throw NSError(domain: "TahoeClient", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to cast XPC proxy."])
        }
        
        return proxy
    }
    
    // MARK: - Resolve Control Center Items (Function 2/3)
    /// Asynchronously requests Tahoe menu bar items from the XPC helper service with a 600ms client watchdog.
    public func resolveControlCenterItems() async -> [MenuBarItemDescriptor] {
        do {
            let service = try getService()
            
            return try await withThrowingTaskGroup(of: [MenuBarItemDescriptor].self) { group in
                // Task 1: Remote XPC Call
                group.addTask {
                    return await withCheckedContinuation { continuation in
                        service.scanSubApplicationMenus { items, error in
                            guard let items = items, error == nil else {
                                continuation.resume(returning: [])
                                return
                            }
                            
                            let descriptors = items.map { item in
                                MenuBarItemDescriptor(
                                    bundleIdentifier: item.owningBundleIdentifier,
                                    itemTitle: item.title,
                                    windowId: 0,
                                    frame: CGRect(x: item.frameX, y: item.frameY, width: item.frameWidth, height: item.frameHeight),
                                    isSystemProtected: true
                                )
                            }
                            continuation.resume(returning: descriptors)
                        }
                    }
                }
                
                // Task 2: 600ms Client Timeout Watchdog
                group.addTask {
                    try await Task.sleep(nanoseconds: 600_000_000)
                    throw NSError(domain: "TahoeClient", code: 408, userInfo: [NSLocalizedDescriptionKey: "Client-side XPC timeout (600ms exceeded)."])
                }
                
                guard let firstResult = try await group.next() else {
                    return []
                }
                group.cancelAll()
                return firstResult
            }
        } catch {
            LoggerService.shared.log(level: .warning, category: "TahoeClient", message: "Failed or timed out fetching Tahoe items: \(error.localizedDescription)")
            return []
        }
    }
    
    // MARK: - Reset Control Center Session (Function 3/3)
    /// Cleans up invalid connection instances to prepare for a fresh reconnect.
    public func resetControlCenterSession() {
        connection?.invalidate()
        connection = nil
    }
}
