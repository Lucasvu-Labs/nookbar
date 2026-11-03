//
//  TahoeXPCProtocol.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: TahoeXPC Layer
//  Description: Formal NSXPC protocol defining the inter-process communication interface
//               between Furl main app and the isolated Tahoe helper service (macOS 26).
//               Uses @objc NSSecureCoding classes for robust, crash-free XPC serialization.
//

import Foundation

// MARK: - Tahoe Item Descriptor (NSSecureCoding)
@objc(TahoeItemDescriptor)
public final class TahoeItemDescriptor: NSObject, NSSecureCoding {
    public static var supportsSecureCoding: Bool = true
    
    @objc public let identifier: String
    @objc public let title: String
    @objc public let owningBundleIdentifier: String
    @objc public let frameX: Double
    @objc public let frameY: Double
    @objc public let frameWidth: Double
    @objc public let frameHeight: Double
    
    @objc public init(
        identifier: String,
        title: String,
        owningBundleIdentifier: String,
        frameX: Double,
        frameY: Double,
        frameWidth: Double,
        frameHeight: Double
    ) {
        self.identifier = identifier
        self.title = title
        self.owningBundleIdentifier = owningBundleIdentifier
        self.frameX = frameX
        self.frameY = frameY
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        super.init()
    }
    
    public func encode(with coder: NSCoder) {
        coder.encode(identifier as NSString, forKey: "identifier")
        coder.encode(title as NSString, forKey: "title")
        coder.encode(owningBundleIdentifier as NSString, forKey: "owningBundleIdentifier")
        coder.encode(frameX, forKey: "frameX")
        coder.encode(frameY, forKey: "frameY")
        coder.encode(frameWidth, forKey: "frameWidth")
        coder.encode(frameHeight, forKey: "frameHeight")
    }
    
    public required init?(coder: NSCoder) {
        guard let id = coder.decodeObject(of: NSString.self, forKey: "identifier") as String?,
              let t = coder.decodeObject(of: NSString.self, forKey: "title") as String?,
              let bId = coder.decodeObject(of: NSString.self, forKey: "owningBundleIdentifier") as String? else {
            return nil
        }
        self.identifier = id
        self.title = t
        self.owningBundleIdentifier = bId
        self.frameX = coder.decodeDouble(forKey: "frameX")
        self.frameY = coder.decodeDouble(forKey: "frameY")
        self.frameWidth = coder.decodeDouble(forKey: "frameWidth")
        self.frameHeight = coder.decodeDouble(forKey: "frameHeight")
        super.init()
    }
}

// MARK: - Tahoe Element Details (NSSecureCoding)
@objc(TahoeElementDetails)
public final class TahoeElementDetails: NSObject, NSSecureCoding {
    public static var supportsSecureCoding: Bool = true
    
    @objc public let identifier: String
    @objc public let role: String
    @objc public let subrole: String?
    @objc public let isEnabled: Bool
    
    @objc public init(identifier: String, role: String, subrole: String?, isEnabled: Bool) {
        self.identifier = identifier
        self.role = role
        self.subrole = subrole
        self.isEnabled = isEnabled
        super.init()
    }
    
    public func encode(with coder: NSCoder) {
        coder.encode(identifier as NSString, forKey: "identifier")
        coder.encode(role as NSString, forKey: "role")
        if let sub = subrole { coder.encode(sub as NSString, forKey: "subrole") }
        coder.encode(isEnabled, forKey: "isEnabled")
    }
    
    public required init?(coder: NSCoder) {
        guard let id = coder.decodeObject(of: NSString.self, forKey: "identifier") as String?,
              let r = coder.decodeObject(of: NSString.self, forKey: "role") as String? else {
            return nil
        }
        self.identifier = id
        self.role = r
        self.subrole = coder.decodeObject(of: NSString.self, forKey: "subrole") as String?
        self.isEnabled = coder.decodeBool(forKey: "isEnabled")
        super.init()
    }
}

// MARK: - Tahoe XPC Protocol
@objc public protocol TahoeXPCProtocol {
    // MARK: - Scan Sub Application Menus (Function 1/2)
    /// Instructs the isolated helper process to scan the Control Center bundle and its wrapped sub-items.
    func scanSubApplicationMenus(completion: @escaping ([TahoeItemDescriptor]?, Error?) -> Void)
    
    // MARK: - Query Element Details (Function 2/2)
    /// Queries granular AX attributes for a specific Tahoe element identifier.
    func queryElementDetails(elementId: String, completion: @escaping (TahoeElementDetails?, Error?) -> Void)
}
