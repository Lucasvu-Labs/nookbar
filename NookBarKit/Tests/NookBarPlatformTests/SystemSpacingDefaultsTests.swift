import CoreFoundation
import Foundation
import NookBarCore
import Testing

@testable import NookBarPlatform

/// The adapter on a test domain of its own, deleted after each test (INV3 of slice 13): nothing here touches the global
/// domain.
@Suite("System spacing defaults", .serialized)
struct SystemSpacingDefaultsTests {
    static let keys = ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"]

    /// A fresh domain, and a cleanup that deletes both keys from both host layers.
    static func domain() -> (name: String, clean: () -> Void) {
        let name = "com.lucasvu-labs.nookbar.tests.spacing." + UUID().uuidString
        return (
            name,
            {
                for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
                    for key in keys {
                        CFPreferencesSetValue(key as CFString, nil, name as CFString, kCFPreferencesCurrentUser, host)
                    }
                    CFPreferencesSynchronize(name as CFString, kCFPreferencesCurrentUser, host)
                }
            }
        )
    }

    static func value(_ key: String, _ domain: String, _ host: CFString) -> Int? {
        (CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, host) as? NSNumber)?
            .intValue
    }

    static func set(_ key: String, _ value: Int, _ domain: String, _ host: CFString) {
        CFPreferencesSetValue(
            key as CFString, NSNumber(value: value), domain as CFString, kCFPreferencesCurrentUser, host)
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, host)
    }

    @Test("R1.a: Apply writes both keys as integers for the current host and reads them back")
    func apply() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        let store = SystemSpacingDefaults(domain: name)
        try store.apply(SystemSpacing(spacing: 8, padding: 6))
        #expect(Self.value("NSStatusItemSpacing", name, kCFPreferencesCurrentHost) == 8)
        #expect(Self.value("NSStatusItemSelectionPadding", name, kCFPreferencesCurrentHost) == 6)
        #expect(Self.value("NSStatusItemSpacing", name, kCFPreferencesAnyHost) == nil)
        #expect(store.current() == SpacingReading(spacing: 8, padding: 6))
    }

    @Test("R1.c: a failed synchronization puts the old values back and throws code 1", .tags(.negative))
    func notSynchronized() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        Self.set("NSStatusItemSpacing", 10, name, kCFPreferencesCurrentHost)
        Self.set("NSStatusItemSelectionPadding", 4, name, kCFPreferencesCurrentHost)
        let store = SystemSpacingDefaults(domain: name, synchronize: { _, _ in false }, afterWrite: {})
        #expect(throws: SystemSpacingError.notSynchronized) {
            try store.apply(SystemSpacing(spacing: 8, padding: 6))
        }
        #expect(store.current() == SpacingReading(spacing: 10, padding: 4))
    }

    @Test("R1.c: a read-back that differs puts the old values back, deleting a key that was not set", .tags(.negative))
    func readBackDiffers() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        Self.set("NSStatusItemSpacing", 10, name, kCFPreferencesCurrentHost)
        let store = SystemSpacingDefaults(
            domain: name, synchronize: SystemSpacingDefaults.synchronize,
            afterWrite: {
                CFPreferencesSetValue(
                    "NSStatusItemSpacing" as CFString, NSNumber(value: 3), name as CFString, kCFPreferencesCurrentUser,
                    kCFPreferencesCurrentHost)
            })
        #expect(throws: SystemSpacingError.readBackDiffers) {
            try store.apply(SystemSpacing(spacing: 8, padding: 6))
        }
        #expect(Self.value("NSStatusItemSpacing", name, kCFPreferencesCurrentHost) == 10)
        #expect(Self.value("NSStatusItemSelectionPadding", name, kCFPreferencesCurrentHost) == nil)
    }

    @Test("R2.a: Restore deletes both keys from the current host and from any host")
    func restore() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            Self.set("NSStatusItemSpacing", 12, name, host)
            Self.set("NSStatusItemSelectionPadding", 5, name, host)
        }
        let store = SystemSpacingDefaults(domain: name)
        try store.restore()
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            for key in Self.keys {
                #expect(Self.value(key, name, host) == nil)
            }
        }
        #expect(store.current() == SpacingReading())
    }

    @Test("R2.b: Restore with no key set writes nothing and does not fail", .tags(.negative))
    func restoreUnset() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        let store = SystemSpacingDefaults(
            domain: name,
            synchronize: { _, _ in
                Issue.record("synchronized with nothing to restore"); return true
            },
            afterWrite: {})
        try store.restore()
        #expect(store.current() == SpacingReading())
    }

    @Test(
        "R2: a key written as text, as `defaults write -g` without -int does, is still deleted by Restore",
        .tags(.negative))
    func restoresText() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        CFPreferencesSetValue(
            "NSStatusItemSpacing" as CFString, "12" as CFString, name as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(name as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let store = SystemSpacingDefaults(domain: name)
        #expect(store.current() == SpacingReading(spacing: 12))
        try store.restore()
        #expect(
            CFPreferencesCopyValue(
                "NSStatusItemSpacing" as CFString, name as CFString, kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost) == nil)
    }

    @Test("R1.c: a failed Apply puts back a value written as text exactly as it was", .tags(.negative))
    func putsBackText() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        CFPreferencesSetValue(
            "NSStatusItemSpacing" as CFString, "6.5" as CFString, name as CFString, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(name as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let store = SystemSpacingDefaults(domain: name, synchronize: { _, _ in false }, afterWrite: {})
        #expect(throws: SystemSpacingError.notSynchronized) {
            try store.apply(SystemSpacing(spacing: 8, padding: 6))
        }
        let back = CFPreferencesCopyValue(
            "NSStatusItemSpacing" as CFString, name as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        #expect(back as? String == "6.5")
    }

    @Test(
        "R2, R4: text that is no whole number, such as inf or 1e30, reads as unset and Restore deletes it",
        .tags(.negative))
    func textThatIsNoNumber() throws {
        let (name, clean) = Self.domain()
        defer { clean() }
        for (key, text) in [("NSStatusItemSpacing", "inf"), ("NSStatusItemSelectionPadding", "1e30")] {
            CFPreferencesSetValue(
                key as CFString, text as CFString, name as CFString, kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost)
        }
        CFPreferencesSynchronize(name as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        let store = SystemSpacingDefaults(domain: name)
        #expect(store.current() == SpacingReading())
        try store.restore()
        for key in Self.keys {
            #expect(Self.value(key, name, kCFPreferencesCurrentHost) == nil)
            #expect(
                CFPreferencesCopyValue(
                    key as CFString, name as CFString, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
                    == nil)
        }
    }

    @Test("R4.c: the current host's value wins; any host's counts when the current host has none")
    func effectiveValue() {
        let (name, clean) = Self.domain()
        defer { clean() }
        Self.set("NSStatusItemSpacing", 30, name, kCFPreferencesAnyHost)
        Self.set("NSStatusItemSelectionPadding", 4, name, kCFPreferencesAnyHost)
        Self.set("NSStatusItemSelectionPadding", 7, name, kCFPreferencesCurrentHost)
        #expect(SystemSpacingDefaults(domain: name).current() == SpacingReading(spacing: 30, padding: 7))
    }
}
