import Foundation
import Testing

/// Every interface string ships with a reviewed Vietnamese translation (ADR-WS-2026-10-22-004): `make strings-check`
/// runs this suite after `make strings-in-sync` has checked that the catalogs hold every string in the code.
@Suite("String Catalogs")
nonisolated struct StringCatalogTests {
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // NookBarUITests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // NookBarKit
        .deletingLastPathComponent()

    static let catalogs = [
        "NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings",
        "NookBar/Localizable.xcstrings",
        "NookBar/InfoPlist.xcstrings",
        "NookBar/AppShortcuts.xcstrings",
    ]

    @Test("the project ships English and Vietnamese")
    func knownRegions() throws {
        let project = try String(
            contentsOf: Self.repository.appending(path: "NookBar.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        let regions = try #require(project.firstMatch(of: /knownRegions = \(([^)]*)\)/)).1
        let names = regions.split(whereSeparator: { ",\n\t ".contains($0) }).map(String.init)
        #expect(Set(names).isSuperset(of: ["en", "vi"]))
    }

    @Test("every entry has a reviewed Vietnamese translation with the English placeholders", arguments: catalogs)
    func complete(path: String) throws {
        let data = try Data(contentsOf: Self.repository.appending(path: path))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(catalog["sourceLanguage"] as? String == "en")

        var problems: [String] = []
        for (key, value) in catalog["strings"] as? [String: Any] ?? [:] {
            guard let entry = value as? [String: Any], entry["shouldTranslate"] as? Bool != false else { continue }
            if entry["extractionState"] as? String == "stale" {
                problems.append("\(key): stale, no longer in the code")
                continue
            }
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            let english = Self.units(in: localizations["en"]).first?.value ?? key
            let vietnamese = Self.units(in: localizations["vi"])
            if vietnamese.isEmpty || vietnamese.contains(where: { $0.state != "translated" }) {
                problems.append("\(key): no reviewed Vietnamese translation")
            } else if vietnamese.contains(where: { Self.placeholders(in: $0.value) != Self.placeholders(in: english) })
            {
                problems.append("\(key): the Vietnamese placeholders differ from the English ones")
            }
        }
        #expect(problems.isEmpty, "\(path):\n\(problems.sorted().joined(separator: "\n"))")
    }

    /// Info.plist keys the app sets as build settings that are not text a person reads.
    static let infoPlistKeysWithoutText: Set<String> = ["LSUIElement", "LSApplicationCategoryType", "NSPrincipalClass"]

    /// An `INFOPLIST_KEY_*` text setting reaches the catalog only when Xcode's IDE builds the app, so `make check`
    /// compares the app target's settings with the catalog itself.
    @Test("every text the app's Info.plist settings add is in InfoPlist.xcstrings, translated")
    func infoPlistSettingsAreTranslated() throws {
        let project = try String(
            contentsOf: Self.repository.appending(path: "NookBar.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )
        let appConfigurations = project.components(separatedBy: "isa = XCBuildConfiguration;")
            .filter { $0.contains("PRODUCT_BUNDLE_IDENTIFIER = \"com.lucasvu-labs.nookbar\";") }
        let keys = Set(
            appConfigurations.flatMap { $0.matches(of: #/INFOPLIST_KEY_(\w+) = /#).map { String($0.output.1) } }
        )
        .subtracting(Self.infoPlistKeysWithoutText)
        #expect(!keys.isEmpty)

        let data = try Data(contentsOf: Self.repository.appending(path: "NookBar/InfoPlist.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = catalog["strings"] as? [String: Any] ?? [:]
        let missing = keys.filter { key in
            let localizations = (strings[key] as? [String: Any])?["localizations"] as? [String: Any]
            let vietnamese = Self.units(in: localizations?["vi"])
            return vietnamese.isEmpty || vietnamese.contains { $0.state != "translated" }
        }
        #expect(missing.isEmpty, "Add these to NookBar/InfoPlist.xcstrings with Vietnamese: \(missing.sorted())")
    }

    /// The string units of one localization, plural and device variations included.
    static func units(in localization: Any?) -> [(state: String, value: String)] {
        guard let localization = localization as? [String: Any] else { return [] }
        var found: [(state: String, value: String)] = []
        if let unit = localization["stringUnit"] as? [String: Any] {
            found.append((unit["state"] as? String ?? "", unit["value"] as? String ?? ""))
        }
        if let variations = localization["variations"] as? [String: Any] {
            for case let group as [String: Any] in variations.values {
                for variation in group.values {
                    found += units(in: variation)
                }
            }
        }
        return found
    }

    static func placeholders(in text: String) -> [String] {
        text.matches(of: /%(\d+\$)?(ll|l)?[@dDuUxXoOfeEgGcCsSpaA]/).map { String($0.output.0) }.sorted()
    }
}
