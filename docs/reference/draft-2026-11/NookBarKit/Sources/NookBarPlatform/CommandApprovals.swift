import CryptoKit
import Foundation
import NookBarCore
import Security
import os

/// Where Furl keeps the secret it signs approved commands with.
public protocol ApprovalKeyStoring: Sendable {
    /// The saved key, or `nil` when there is none yet or it cannot be read.
    func readKey() -> Data?
    /// Saves a first key; `false` when one is already there or saving failed.
    func addKey(_ key: Data) -> Bool
}

/// Signs approved commands with HMAC-SHA256 under a 256-bit key that only Furl reads, and checks those signatures
/// before a shell-command rule runs (ADR-FURL-2026-10-22-005). The key stays in memory once read.
public final class CommandApprovals: CommandApproving {
    private let store: any ApprovalKeyStoring
    private let cachedKey = OSAllocatedUnfairLock<Data?>(initialState: nil)
    /// Keeps these signatures apart from anything else signed with the same key.
    static let context = Data("com.lucasvu-labs.nookbar.script-rule.v1\n".utf8)

    public init(store: any ApprovalKeyStoring = KeychainApprovalKeyStore()) {
        self.store = store
    }

    @concurrent
    public func approve(_ command: String) async -> String? {
        guard let key = key(creatingIfMissing: true) else { return nil }
        let code = HMAC<SHA256>.authenticationCode(for: Self.context + Data(command.utf8), using: key)
        return code.map { String(format: "%02x", $0) }.joined()
    }

    @concurrent
    public func isApproved(_ command: String, approval: String?) async -> Bool {
        guard let approval, let code = Self.bytes(hex: approval), code.count == SHA256.byteCount,
            let key = key(creatingIfMissing: false)
        else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            code, authenticating: Self.context + Data(command.utf8), using: key)
    }

    private func key(creatingIfMissing: Bool) -> SymmetricKey? {
        if let cached = cachedKey.withLock({ $0 }) { return SymmetricKey(data: cached) }
        var data = store.readKey()
        if data == nil, creatingIfMissing {
            let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            // Another approval may have saved a key first; then use that one.
            data = store.addKey(fresh) ? fresh : store.readKey()
        }
        guard let data, data.count == 32 else { return nil }
        cachedKey.withLock { $0 = data }
        return SymmetricKey(data: data)
    }

    /// Lowercase or uppercase hex, two digits a byte; `nil` for anything else.
    static func bytes(hex: String) -> Data? {
        let digits = Array(hex.utf8)
        guard digits.count.isMultiple(of: 2) else { return nil }
        var bytes = Data(capacity: digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = nibble(digits[index]), let low = nibble(digits[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
        }
        return bytes
    }

    private static func nibble(_ digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): digit - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}

/// The key as a generic password in the login keychain. macOS trusts the app that made the item and asks the user
/// before any other app reads it. Builds signed only to run locally change identity with every build, so macOS may
/// ask once per build. The data protection keychain would also keep other apps from replacing the item, but it needs
/// a provisioning profile (ADR-FURL-2026-10-22-005).
public struct KeychainApprovalKeyStore: ApprovalKeyStoring {
    public static let defaultService = "com.lucasvu-labs.nookbar"
    static let account = "script-rule-approval-key"
    let service: String

    /// `service` is changed only by checks that must not touch Furl's real key.
    public init(service: String = Self.defaultService) {
        self.service = service
    }

    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
    }

    public func readKey() -> Data? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else {
            if status != errSecItemNotFound {
                FurlLog.rules.error("Could not read the command approval key: OSStatus \(status, privacy: .public)")
            }
            return nil
        }
        return result as? Data
    }

    public func addKey(_ key: Data) -> Bool {
        var attributes = item
        attributes[kSecValueData as String] = key
        attributes[kSecAttrLabel as String] = "Furl: approvals for shell-command rules"
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess, status != errSecDuplicateItem {
            FurlLog.rules.error("Could not save the command approval key: OSStatus \(status, privacy: .public)")
        }
        return status == errSecSuccess
    }
}
