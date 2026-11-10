import Foundation
import Testing

/// Where the global spacing keys may be written (R3 of slice 13, ADR-FURL-2026-11-03-005): only the adapter of the
/// shipped code names the global preferences calls and the two keys.
@Suite("Spacing boundaries")
struct SpacingBoundaryTests {
    static let adapter = "NookBarKit/Sources/NookBarPlatform/SystemSpacingDefaults.swift"
    static let tokens = [
        "CFPreferencesSetValue", "kCFPreferencesAnyApplication", "NSStatusItemSpacing", "NSStatusItemSelectionPadding",
    ]
    /// Other ways to write the global domain or another app's, which no shipped file uses (INV2).
    static let otherWriters = [
        "CFPreferencesSetAppValue", "CFPreferencesSetMultiple", "setPersistentDomain", "globalDomain",
    ]

    @Test("R3.a: only the spacing adapter writes global preferences or names the two keys", .tags(.negative))
    func onlyTheAdapter() throws {
        let files = try SourceScan.shippedFiles()
        var problems: [String] = []
        for file in files where file.path != Self.adapter {
            for token in Self.tokens where file.text.contains(token) {
                problems.append("\(file.path): \(token)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
        let adapter = try #require(files.first { $0.path == Self.adapter })
        #expect(Self.tokens.allSatisfy(adapter.text.contains))
        let others = files.flatMap { file in Self.otherWriters.filter(file.text.contains).map { "\(file.path): \($0)" }
        }
        #expect(others.isEmpty, "\(others.joined(separator: "\n"))")
    }

    @Test("INV3: no test builds the adapter on the real global domain", .tags(.negative))
    func testsUseTheirOwnDomain() throws {
        let tests = SourceScan.repository.appending(path: "NookBarKit/Tests")
        let enumerator = FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil)
        var problems: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift", url.lastPathComponent != "SpacingBoundaryTests.swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains("SystemSpacingDefaults()") || text.contains("SystemSpacingDefaults(domain: nil") {
                problems.append(url.lastPathComponent)
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }
}
