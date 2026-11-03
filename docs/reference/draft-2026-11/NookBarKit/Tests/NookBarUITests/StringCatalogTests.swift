import Foundation
import Testing

/// Every String Catalog of Furl has a reviewed translation in each language the project ships, keeps no key the
/// code dropped, and keeps the English text's placeholders (ADR-WS-2026-10-22-004). `make strings-check` runs only
/// this suite.
@Suite("String Catalogs")
struct StringCatalogTests {
    /// The furl folder: this file sits in FurlKit/Tests/FurlUITests.
    static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Every catalog in the repository, as a path from its root, outside build products and the prototype in docs.
    static let catalogs: [String] = {
        let prefix = repository.path(percentEncoded: false)
        guard
            let walk = FileManager.default.enumerator(
                at: repository, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        else { return [] }
        var found: [String] = []
        for case let url as URL in walk {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isFolder, ["build", "docs"].contains(url.lastPathComponent) {
                walk.skipDescendants()
            } else if url.pathExtension == "xcstrings" {
                found.append(String(url.path(percentEncoded: false).dropFirst(prefix.count)))
            }
        }
        return found.sorted()
    }()

    /// The languages in the project's known regions besides Base and the English source.
    static func translatedLanguages() throws -> [String] {
        let project = try String(
            contentsOf: repository.appending(path: "NookBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        guard let regions = project.firstMatch(of: /knownRegions = \(([^)]*)\);/) else { return [] }
        return regions.1.split { $0 == "," || $0.isWhitespace }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            .filter { !$0.isEmpty && $0 != "Base" && $0 != "en" }
    }

    /// Info.plist keys macOS shows people in their language, besides the permission prompts' usage descriptions.
    static let shownInfoKeys: Set<String> = ["CFBundleDisplayName", "NSHumanReadableCopyright"]

    /// The Info.plist texts people see, by key, from the app's Info.plist and its `INFOPLIST_KEY_` build settings. A
    /// command-line build does not add them to InfoPlist.xcstrings; Xcode does only when it builds the app itself.
    static func shownInfoTexts() throws -> [String: String] {
        let plist = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: repository.appending(path: "NookBar/Info.plist")), format: nil)
        var texts = (plist as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        let project = try String(
            contentsOf: repository.appending(path: "NookBar.xcodeproj/project.pbxproj"), encoding: .utf8)
        for setting in project.matches(of: /INFOPLIST_KEY_(\w+) = "?(.*?)"?;/) {
            texts[String(setting.1)] = String(setting.2)
        }
        return texts.filter { $0.key.hasSuffix("UsageDescription") || shownInfoKeys.contains($0.key) }
    }

    @Test("the project ships Vietnamese, the check finds the catalogs, and no catalog has a language the project lacks")
    func setup() throws {
        let languages = try Self.translatedLanguages()
        #expect(languages.contains("vi"))
        #expect(Self.catalogs.contains("NookBarKit/Sources/NookBarUI/Resources/Localizable.xcstrings"))
        #expect(Self.catalogs.contains("NookBar/Localizable.xcstrings"))
        #expect(Self.catalogs.contains("NookBar/InfoPlist.xcstrings"))
        // A column added without its region would ship a language nobody checks.
        for path in Self.catalogs {
            let columns = Set(try Self.catalog(path).strings.values.flatMap { ($0.localizations ?? [:]).keys })
            let unknown = columns.subtracting(languages + ["en"]).sorted()
            #expect(unknown.isEmpty, "\(path) has \(unknown), which are not known regions of the project")
        }
    }

    @Test("every entry is translated, reviewed and still in the code", arguments: catalogs)
    func complete(_ path: String) throws {
        let catalog = try Self.catalog(path)
        let problems = catalog.problems(languages: try Self.translatedLanguages())
        #expect(catalog.sourceLanguage == "en")
        #expect(problems.isEmpty, "\(path)\n\(problems.joined(separator: "\n"))")
    }

    @Test("every Info.plist text people see, permission prompts included, is in InfoPlist.xcstrings as it reads now")
    func infoPlistTexts() throws {
        let texts = try Self.shownInfoTexts()
        let catalog = try Self.catalog("NookBar/InfoPlist.xcstrings")
        #expect(!texts.isEmpty)
        for (key, text) in texts.sorted(by: { $0.key < $1.key }) {
            let english = catalog.strings[key]?.localizations?["en"]?.plainText
            #expect(
                english == text, "InfoPlist.xcstrings: \(key) is missing or its English text differs from Info.plist")
        }
    }

    private static func catalog(_ path: String) throws -> StringCatalog {
        try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: repository.appending(path: path)))
    }
}

/// The parts of a String Catalog the check reads.
private struct StringCatalog: Decodable {
    struct Entry: Decodable {
        var extractionState: String?
        var shouldTranslate: Bool?
        var localizations: [String: Localization]?
    }

    struct Localization: Decodable {
        var stringUnit: StringUnit?
        var variations: [String: [String: Localization]]?
        var substitutions: [String: Substitution]?

        /// Every text in it, those of its variations and substitutions included.
        var units: [StringUnit] {
            let variants = (variations ?? [:]).values.flatMap(\.values)
            let substituted = (substitutions ?? [:]).values.flatMap { ($0.variations ?? [:]).values.flatMap(\.values) }
            return [stringUnit].compactMap { $0 } + (variants + substituted).flatMap(\.units)
        }

        /// One plain text, without plural or device variations.
        var plainText: String? {
            variations == nil && substitutions == nil ? stringUnit?.value : nil
        }
    }

    struct Substitution: Decodable {
        var variations: [String: [String: Localization]]?
    }

    struct StringUnit: Decodable {
        var state: String
        var value: String
    }

    var sourceLanguage: String
    var strings: [String: Entry]

    func problems(languages: [String]) -> [String] {
        strings.keys.sorted().flatMap { key -> [String] in
            guard let entry = strings[key], entry.shouldTranslate != false else { return [] }
            if entry.extractionState == "stale" { return ["stale, no longer in the code: \(key)"] }
            // Keys are the English text, except in InfoPlist.xcstrings, where the English value holds it.
            let source = entry.localizations?["en"]?.plainText ?? key
            return languages.flatMap { language -> [String] in
                guard let translation = entry.localizations?[language], !translation.units.isEmpty else {
                    return ["no \(language) translation: \(key)"]
                }
                var problems: [String] = []
                if translation.units.contains(where: { $0.state != "translated" }) {
                    problems.append("\(language) translation not reviewed: \(key)")
                }
                if let text = translation.plainText, Placeholders.of(text) != Placeholders.of(source) {
                    problems.append("\(language) placeholders differ from the English text: \(key)")
                }
                return problems
            }
        }
    }
}

/// Format placeholders by their conversion, ignoring positions, flags and widths: "%2$lld" counts as "lld".
private enum Placeholders {
    static func of(_ text: String) -> [String] {
        let plain = text.replacing("%%", with: "").replacing(/%#@\w+@/, with: "")
        return plain.matches(
            of: /%(?:\d+\$)?[-+#0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(hh|h|ll|l|q|z|t|j)?([@dDiuUxXoOfFeEgGcCsSpaA])/
        )
        .map { String($0.output.1 ?? "") + String($0.output.2) }
        .sorted()
    }
}
