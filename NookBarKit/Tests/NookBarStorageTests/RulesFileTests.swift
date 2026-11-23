import Darwin
import Foundation
import NookBarCore
import NookBarStorage
import Testing

/// `rules.json` and `rule-log.json` (R1, R8 of slice 9, RULE-10, RULE-18).
@MainActor
@Suite("Rules files")
struct RulesFileTests {
    private func store(_ folder: borrowing TemporaryFolder) throws -> DataStore {
        let store = DataStore(folder: folder.data, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        _ = try store.prepare()
        return store
    }

    private let office = Rule(
        id: unwrapped(UUID(uuidString: "00000000-0000-4000-8000-000000000001")), name: "Office",
        trigger: .wifiJoined(networkName: "Office"), action: .showZone(.hidden, seconds: 10))

    @Test("with no rules.json there is no rule; a save writes it, 0600 with schemaVersion 1, and it reads back (R1.a)")
    func saveAndReadBack() throws {
        let folder = try TemporaryFolder()
        let file = RulesFile(store: try store(folder))
        #expect(file.rules == RuleSet())
        #expect(file.setAsideName == nil)
        file.save(RuleSet(rules: [office]))
        #expect(mode(folder.url("rules.json")) == 0o600)
        #expect((folder.text("rules.json") ?? "").contains("\"schemaVersion\" : 1"))
        #expect(RulesFile(store: try store(folder)).rules == RuleSet(rules: [office]))
    }

    @Test("an unreadable rules.json is set aside, and NookBar starts with no rule (R1.b)", .tags(.negative))
    func unreadable() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(#"{"schemaVersion": 1, "rules": [ {"#, to: "rules.json")
        let file = RulesFile(store: try store(folder))
        #expect(file.rules == RuleSet())
        let name = try #require(file.setAsideName)
        #expect(name.hasPrefix("rules.unreadable-") && name.hasSuffix(".json"))
        #expect(folder.names().contains(name))
        #expect(!folder.names().contains("rules.json"))
    }

    @Test("saving what the file holds writes nothing, and an empty set never makes the file", .tags(.negative))
    func unchanged() throws {
        let folder = try TemporaryFolder()
        let file = RulesFile(store: try store(folder))
        file.save(RuleSet())
        #expect(folder.text("rules.json") == nil)
        file.save(RuleSet(rules: [office]))
        try FileManager.default.removeItem(at: folder.url("rules.json"))
        file.save(RuleSet(rules: [office]))
        #expect(folder.text("rules.json") == nil)
    }

    @Test("rules this build cannot read survive a save (R1.f)")
    func keepsUnreadRules() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write(
            #"{"schemaVersion": 1, "rules": [{"id": "00000000-0000-4000-8000-000000000009", "name": "Moon", "isEnabled": true, "trigger": {"kind": "lunarPhase"}, "action": {"kind": "showZone", "zone": "hidden", "seconds": 5}}]}"#,
            to: "rules.json")
        let file = RulesFile(store: try store(folder))
        #expect(file.rules.notLoaded == 1)
        var rules = file.rules
        rules.rules.append(office)
        file.save(rules)
        let text = folder.text("rules.json") ?? ""
        #expect(text.contains("lunarPhase"))
        #expect(text.contains("Office"))
    }

    @Test("the rule log is written 300 ms after the last change, not before, and never when nothing changed (R8)")
    func logQuietPeriod() async throws {
        let folder = try TemporaryFolder()
        let file = RuleLogFile(store: try store(folder), quietPeriod: .milliseconds(50))
        #expect(file.log == RuleLog())
        var log = RuleLog()
        log.add(
            RuleLogEntry(date: Date(timeIntervalSince1970: 1_800_000_000), rule: office.id, outcome: .switchedProfile),
            now: Date(timeIntervalSince1970: 1_800_000_000))
        file.update(log)
        #expect(folder.text("rule-log.json") == nil)
        for _ in 0..<100 where folder.text("rule-log.json") == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(mode(folder.url("rule-log.json")) == 0o600)
        #expect(RuleLogFile(store: try store(folder)).log == log)
        try FileManager.default.removeItem(at: folder.url("rule-log.json"))
        file.update(log)
        file.flush()
        #expect(folder.text("rule-log.json") == nil)
    }

    @Test("flush writes a waiting change at once; an empty log never makes the file", .tags(.negative))
    func logFlush() throws {
        let folder = try TemporaryFolder()
        let file = RuleLogFile(store: try store(folder))
        file.update(RuleLog())
        file.flush()
        #expect(folder.text("rule-log.json") == nil)
        let log = RuleLog(entries: [
            RuleLogEntry(
                date: Date(timeIntervalSince1970: 1_800_000_000), rule: office.id, outcome: .skipped(.notApproved))
        ])
        file.update(log)
        file.flush()
        #expect((folder.text("rule-log.json") ?? "").contains("not-approved"))
    }

    @Test("an unreadable rule log is set aside and the log starts empty", .tags(.negative))
    func logUnreadable() throws {
        let folder = try TemporaryFolder()
        try folder.makeData()
        try folder.write("{\"schemaVersion\": 1, \"entries\": 7}", to: "rule-log.json")
        let file = RuleLogFile(store: try store(folder))
        #expect(file.log == RuleLog())
        #expect(folder.names().contains { $0.hasPrefix("rule-log.unreadable-") })
    }
}
