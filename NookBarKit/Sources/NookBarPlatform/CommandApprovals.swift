import CryptoKit
import Foundation
import NookBarCore
import Security
import Synchronization

/// Where NookBar keeps the key its approvals are signed with (RULE-11, ADR-FURL-2026-10-22-005). Tests give a store in
/// memory; agents never run the keychain's.
public protocol ApprovalKeyStoring: Sendable {
    /// The key, or nil while NookBar has none. Throws `ApprovalError.keychain` when the keychain refuses.
    func read() throws -> Data?
    /// Stores `key`; false when a key is there already, as when another copy of NookBar made one meanwhile.
    func create(_ key: Data) throws -> Bool
}

/// NookBar's key as a generic password in the login keychain: service `com.lucasvu-labs.nookbar`, account
/// `script-rule-approval-key`. macOS asks the user before another app reads it. NookBar is not sandboxed and has no
/// provisioning profile, so it cannot use the data protection keychain yet (ADR-FURL-2026-10-22-005).
public struct KeychainApprovalKey: ApprovalKeyStoring {
    public static let service = "com.lucasvu-labs.nookbar"
    public static let account = "script-rule-approval-key"

    public init() {}

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
        ]
    }

    public func read() throws -> Data? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw ApprovalError.keychain(status)
        }
    }

    public func create(_ key: Data) throws -> Bool {
        var item = query
        item[kSecValueData as String] = key
        item[kSecAttrLabel as String] = "NookBar shell rule approvals"
        let status = SecItemAdd(item as CFDictionary, nil)
        switch status {
        case errSecSuccess: return true
        case errSecDuplicateItem: return false
        default: throw ApprovalError.keychain(status)
        }
    }
}

/// Approves commands and AppleScript rules' scripts, and checks approvals (RULE-11, RULE-14, R4 of slice 9,
/// ADR-FURL-2026-10-22-005, ADR-FURL-2026-11-10-004): an approval is HMAC-SHA256 of `ApprovedText.signedMessage` under
/// NookBar's key, which it makes only when the user approves, never while it checks, and keeps in memory once read. A check compares in constant time. The keychain may block
/// while macOS asks the user, so callers on the main actor go through a `@concurrent` function.
public final class CommandApprovals: CommandApproving {
    private let keys: any ApprovalKeyStoring
    private let newKey: @Sendable () -> Data
    /// The key once read or made; the lock also makes two approvals at once make one key (R4.g).
    private let key = Mutex<Data?>(nil)

    public init(
        keys: any ApprovalKeyStoring = KeychainApprovalKey(), newKey: @escaping @Sendable () -> Data = randomKey
    ) {
        self.keys = keys
        self.newKey = newKey
    }

    /// 256 random bits.
    public static func randomKey() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    public func approve(_ text: ApprovedText) async throws -> Data {
        let signing = try key.withLock { cached throws(ApprovalError) -> Data in
            if let cached {
                return cached
            }
            let made = try Self.findOrMake(keys: keys, newKey: newKey)
            cached = made
            return made
        }
        return Self.code(for: text, key: signing)
    }

    public func verify(_ text: ApprovedText, approval: Data?) async -> Bool {
        // A rule without an approval reads no key (R4.d).
        guard let approval else { return false }
        let found = key.withLock { cached -> Data? in
            if let cached {
                return cached
            }
            // Checking never makes a key (R4.f).
            guard let stored = try? keys.read() else { return nil }
            cached = stored
            return stored
        }
        guard let found else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            approval, authenticating: text.signedMessage, using: SymmetricKey(data: found))
    }

    private static func findOrMake(keys: any ApprovalKeyStoring, newKey: () -> Data) throws(ApprovalError) -> Data {
        do {
            if let stored = try keys.read() {
                return stored
            }
            let made = newKey()
            if try keys.create(made) {
                return made
            }
            // Another copy made one between the read and the create: use that one.
            if let stored = try keys.read() {
                return stored
            }
            throw ApprovalError.keychain(errSecItemNotFound)
        } catch let error as ApprovalError {
            throw error
        } catch {
            throw ApprovalError.keychain(errSecInternalError)
        }
    }

    private static func code(for text: ApprovedText, key: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: text.signedMessage, using: SymmetricKey(data: key)))
    }
}
