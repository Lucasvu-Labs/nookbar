import Foundation
import NookBarCore
import NookBarStorage
import Testing

@Suite("FurlFileStore")
struct FurlFileStoreTests {
    @Test("each kind of data round-trips through its own file")
    func roundTrips() throws {
        let folder = try TemporaryFolder()
        let store = FurlFileStore(folder: folder.url)
        var settings = FurlSettings()
        settings.showsOnHover = true
        let profiles = [Profile(name: "Work", arrangement: Arrangement(visible: ["a"], hidden: ["b"]))]
        let rules = [Rule(name: "R", condition: .batteryBelow(percent: 20), action: .showZone(.hidden, seconds: 5))]
        let layout = BarLayout(spacers: [MenuBarSpacer(width: 8)], groups: [ItemGroup(name: "G", itemIDs: ["a"])])

        try store.saveSettings(settings)
        try store.saveProfiles(profiles)
        try store.saveRules(rules)
        try store.saveLayout(layout)

        let reopened = FurlFileStore(folder: folder.url)
        #expect(reopened.loadSettings() == settings)
        #expect(reopened.loadProfiles() == profiles)
        #expect(reopened.loadRules() == rules)
        #expect(reopened.loadLayout() == layout)
    }

    @Test("missing or broken files give the defaults")
    func defaults() throws {
        let folder = try TemporaryFolder()
        try Data("not json".utf8).write(to: folder.url.appending(path: "settings.json"))
        let store = FurlFileStore(folder: folder.url)
        #expect(store.loadSettings() == FurlSettings())
        #expect(store.loadProfiles().isEmpty)
        #expect(store.loadLayout() == BarLayout())
    }

    @Test("a file that cannot be read is kept beside the defaults, never overwritten")
    func unreadableFile() throws {
        let folder = try TemporaryFolder()
        let broken = Data("[{\"name\": 1}]".utf8)
        try broken.write(to: folder.url.appending(path: "profiles.json"))
        let store = FurlFileStore(folder: folder.url)

        #expect(store.loadProfiles().isEmpty)
        try store.saveProfiles([Profile(name: "New")])

        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
            .filter { $0.hasPrefix("profiles.unreadable-") }
        #expect(kept.count == 1)
        #expect(try Data(contentsOf: folder.url.appending(path: kept[0])) == broken)
        #expect(store.loadProfiles().map(\.name) == ["New"])
    }

    @Test("the rule log keeps the newest 200 entries, newest first, and can be cleared")
    func ruleLog() throws {
        let folder = try TemporaryFolder()
        let store = FurlFileStore(folder: folder.url)
        for index in 0..<205 {
            try store.appendRuleLog(
                RuleLogEntry(
                    date: Date(timeIntervalSinceReferenceDate: Double(index)), ruleName: "\(index)", detail: ""))
        }
        let log = store.ruleLog()
        #expect(log.count == 200)
        #expect(log.first?.ruleName == "204")
        try store.clearRuleLog()
        #expect(store.ruleLog().isEmpty)
    }
}

@Suite("SessionMarker")
struct SessionMarkerTests {
    @Test("a session that never ended is reported once at the next start")
    func crashDetection() throws {
        let folder = try TemporaryFolder()
        let marker = SessionMarker(folder: folder.url)
        #expect(!marker.begin())
        #expect(SessionMarker(folder: folder.url).begin())
        marker.end()
        #expect(!SessionMarker(folder: folder.url).begin())
    }
}

/// A scratch folder under the system temporary directory, removed when the test ends.
final class TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(
            path: "FurlTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}
