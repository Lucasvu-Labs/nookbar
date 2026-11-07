import Foundation
import NookBarPlatform
import OSLog
import Testing

@MainActor
@Suite("Data folder in Finder")
struct FinderDataFolderTests {
    private let folder = URL(fileURLWithPath: "/tmp/nookbar-tests-folder", isDirectory: true)

    @Test("Open Data Folder prepares the folder first, then opens it in Finder")
    func preparesThenOpens() throws {
        var steps: [String] = []
        let finder = FinderDataFolder(
            folder: folder,
            prepare: { steps.append("prepare") },
            setAsideCopies: { [] },
            openInFinder: { steps.append("open \($0.path)") },
            revealInFinder: { _ in steps.append("reveal") }
        )
        try finder.open()
        #expect(steps == ["prepare", "open /tmp/nookbar-tests-folder"])
    }

    @Test("a folder that cannot be made opens nothing", .tags(.negative))
    func failureOpensNothing() {
        var opened = 0
        let finder = FinderDataFolder(
            folder: folder,
            prepare: { throw CocoaError(.fileWriteNoPermission) },
            setAsideCopies: { [] },
            openInFinder: { _ in opened += 1 },
            revealInFinder: { _ in }
        )
        #expect(throws: CocoaError.self) { try finder.open() }
        #expect(opened == 0)
    }

    @Test("Reveal selects the newest set-aside copy, and does nothing without one")
    func revealsTheNewestCopy() {
        var revealed: [String] = []
        var copies: [String] = []
        let finder = FinderDataFolder(
            folder: folder,
            prepare: {},
            setAsideCopies: { copies },
            openInFinder: { _ in },
            revealInFinder: { revealed.append($0.lastPathComponent) }
        )
        #expect(finder.newestSetAside == nil)
        finder.revealNewestSetAside()
        #expect(revealed.isEmpty)
        copies = ["settings.unreadable-20261107-101500.json", "settings.unreadable-20261106-090000.json"]
        #expect(finder.newestSetAside == "settings.unreadable-20261107-101500.json")
        finder.revealNewestSetAside()
        #expect(revealed == ["settings.unreadable-20261107-101500.json"])
    }
}

@Suite("Log export")
struct LogExporterTests {
    @Test("a line keeps public strings and numbers, and hides every other value, whatever the store hands back")
    func redaction() {
        let parts: [LogExporter.Part] = [
            .init(literal: "a ", placeholder: "%{public}s", value: .string("1.2.3")),
            .init(literal: " b ", placeholder: "%ld", value: .integer(42)),
            .init(literal: " c ", placeholder: "%{private}s", value: .string("SECRET")),
            .init(literal: " d ", placeholder: "%s", value: .string("SECRET")),
            .init(literal: " e ", placeholder: "%{private}ld", value: .integer(7)),
            .init(literal: " f ", placeholder: "%{bool}d", value: .integer(1)),
            .init(literal: " g ", placeholder: "%s", value: nil),
            .init(literal: " h ", placeholder: "%{public}@", value: .data),
            .init(literal: " i", placeholder: "", value: nil),
        ]
        #expect(
            LogExporter.render(parts)
                == "a 1.2.3 b 42 c <private> d <private> e <private> f true g <private> h <private> i")
    }

    @Test("the export holds NookBar's own entries only, with private values redacted")
    func exportsOwnEntries() throws {
        let subsystem = "com.lucasvu-labs.nookbar.tests-\(UUID().uuidString.prefix(8))"
        let secret = "canary-\(UUID().uuidString.prefix(8))"
        Logger(subsystem: subsystem, category: "test").notice(
            "own entry \(42) with \(secret, privacy: .private)")
        Logger(subsystem: "com.example.other", category: "test").notice("other subsystem entry")
        let file = FileManager.default.temporaryDirectory.appending(path: "nookbar-log-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: file) }
        let count = try LogExporter(subsystem: subsystem).exportLastHour(to: file)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(count == 1)
        #expect(text.contains("own entry 42 with <private>"))
        #expect(!text.contains(secret))
        #expect(!text.contains("other subsystem entry"))
    }
}

@Suite("System facts")
struct SystemFactsTests {
    @Test("the macOS version reads like 27.2 (26B123), and the architecture is arm64 or x86_64")
    func facts() {
        #expect(SystemFacts.macOSVersion().wholeMatch(of: /\d+\.\d+(\.\d+)? \(\w+\)/) != nil)
        #expect(["arm64", "x86_64"].contains(SystemFacts.architecture()))
    }
}
