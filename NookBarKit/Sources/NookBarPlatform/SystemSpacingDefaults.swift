import CoreFoundation
import Foundation
import NookBarCore

/// The one shipped place that writes a domain other than NookBar's own (BAR-08, BAR-09; ADR-FURL-2026-11-03-005): the
/// two status item spacing keys in the global domain, for the current user and the current host, and only when the
/// user presses Apply Spacing or Restore Apple's Spacing. Tests give it a domain of their own (INV3 of slice 13).
public struct SystemSpacingDefaults: SystemSpacingStoring {
    static let spacingKey = "NSStatusItemSpacing"
    static let paddingKey = "NSStatusItemSelectionPadding"

    private let domain: String
    private let synchronize: @Sendable (String, CFString) -> Bool
    private let afterWrite: @Sendable () -> Void

    /// The global domain, `kCFPreferencesAnyApplication`, unless a test names its own.
    public init(domain: String? = nil) {
        self.init(domain: domain, synchronize: Self.synchronize, afterWrite: {})
    }

    /// For tests: a synchronization that may fail, and a write by someone else right after NookBar's (R1.c).
    init(
        domain: String?, synchronize: @escaping @Sendable (String, CFString) -> Bool,
        afterWrite: @escaping @Sendable () -> Void
    ) {
        self.domain = domain ?? (kCFPreferencesAnyApplication as String)
        self.synchronize = synchronize
        self.afterWrite = afterWrite
    }

    static func synchronize(_ domain: String, _ host: CFString) -> Bool {
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, host)
    }

    /// Each key's value for macOS now: the current host's, else any host's (R4).
    public func current() -> SpacingReading {
        SpacingReading(
            spacing: value(Self.spacingKey, kCFPreferencesCurrentHost) ?? value(Self.spacingKey, kCFPreferencesAnyHost),
            padding: value(Self.paddingKey, kCFPreferencesCurrentHost) ?? value(Self.paddingKey, kCFPreferencesAnyHost))
    }

    /// Writes both keys for the current host, synchronizes and reads them back; on any failure it puts back what the
    /// current host had before, deleting a key that was not there, and throws (R1).
    public func apply(_ spacing: SystemSpacing) throws {
        // As stored, whatever its type, so that a failure puts back exactly what was there (review F1).
        let before = (
            spacing: raw(Self.spacingKey, kCFPreferencesCurrentHost),
            padding: raw(Self.paddingKey, kCFPreferencesCurrentHost)
        )
        set(Self.spacingKey, spacing.spacing, kCFPreferencesCurrentHost)
        set(Self.paddingKey, spacing.padding, kCFPreferencesCurrentHost)
        guard synchronize(domain, kCFPreferencesCurrentHost) else {
            putBack(before)
            throw SystemSpacingError.notSynchronized
        }
        afterWrite()
        guard value(Self.spacingKey, kCFPreferencesCurrentHost) == spacing.spacing,
            value(Self.paddingKey, kCFPreferencesCurrentHost) == spacing.padding
        else {
            putBack(before)
            throw SystemSpacingError.readBackDiffers
        }
    }

    /// Deletes both keys from the current host and from any host, so that macOS uses its own defaults; with neither
    /// key set anywhere it writes nothing (R2).
    public func restore() throws {
        let hosts = [kCFPreferencesCurrentHost, kCFPreferencesAnyHost]
        let keys = [Self.spacingKey, Self.paddingKey]
        guard hosts.contains(where: { host in keys.contains { raw($0, host) != nil } }) else { return }
        for host in hosts {
            for key in keys {
                set(key, nil, host)
            }
        }
        guard hosts.allSatisfy({ synchronize(domain, $0) }) else { throw SystemSpacingError.notSynchronized }
        guard !hosts.contains(where: { host in keys.contains { raw($0, host) != nil } }) else {
            throw SystemSpacingError.readBackDiffers
        }
    }

    private func putBack(_ before: (spacing: CFPropertyList?, padding: CFPropertyList?)) {
        CFPreferencesSetValue(
            Self.spacingKey as CFString, before.spacing, domain as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost)
        CFPreferencesSetValue(
            Self.paddingKey as CFString, before.padding, domain as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost)
        _ = synchronize(domain, kCFPreferencesCurrentHost)
    }

    /// The key as stored, of any type; nil when it is not set.
    private func raw(_ key: String, _ host: CFString) -> CFPropertyList? {
        CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, host)
    }

    /// The key as a whole number, rounded: a number, or text that holds one, as `defaults write -g` without `-int`
    /// stores it and AppKit still reads; nil when it is not set, or holds something else, an infinite or not-a-number
    /// value, or one past `Int`'s range, which `Int(exactly:)` refuses rather than stopping NookBar (review F5).
    private func value(_ key: String, _ host: CFString) -> Int? {
        let number: Double? =
            switch raw(key, host) {
            case let number as NSNumber: number.doubleValue
            case let text as String: Double(text.trimmingCharacters(in: .whitespaces))
            default: nil
            }
        return number.flatMap { Int(exactly: $0.rounded()) }
    }

    private func set(_ key: String, _ value: Int?, _ host: CFString) {
        CFPreferencesSetValue(
            key as CFString, value.map { NSNumber(value: $0) }, domain as CFString, kCFPreferencesCurrentUser, host)
    }
}
