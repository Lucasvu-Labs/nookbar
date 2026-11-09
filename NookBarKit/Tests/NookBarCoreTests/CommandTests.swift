import Foundation
import NookBarCore
import Testing

@Suite("nookbar:// links")
struct CommandTests {
    private func read(_ text: String) -> Command? {
        URL(string: text).flatMap(Command.init(link:))
    }

    @Test("show clamps its seconds to 3600 and an unknown settings section opens General")
    func clampsAndDefaults() {
        #expect(read("nookbar://show?zone=hidden&seconds=99999") == .show(.hidden, seconds: 3600))
        #expect(read("nookbar://show?zone=always-hidden&seconds=0") == .show(.alwaysHidden, seconds: 1))
        #expect(read("nookbar://show") == .show(.hidden, seconds: 10))
        #expect(read("nookbar://settings?section=bogus") == .openSettings(.general))
        #expect(read("nookbar://settings?section=about") == .openSettings(.about))
        #expect(read("nookbar://settings") == .openSettings(.general))
    }

    @Test("each host reads as its command")
    func hosts() throws {
        let work = try #require(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        #expect(read("nookbar://toggle") == .toggle(.hidden))
        #expect(read("nookbar://toggle?zone=always-hidden") == .toggle(.alwaysHidden))
        #expect(read("NookBar://Toggle?zone=hidden&utm=x") == .toggle(.hidden))
        #expect(read("nookbar://hide") == .hide)
        #expect(read("nookbar://bar") == .openSecondaryBar)
        #expect(read("nookbar://search") == .openQuickSearch)
        #expect(read("nookbar://focus") == .toggleFocusMode)
        #expect(read("nookbar://profile?name=Work") == .switchProfile(.name("Work")))
        #expect(read("nookbar://profile?id=6F9619FF-8B86-D011-B42D-00C04FC964FF") == .switchProfile(.id(work)))
    }

    @Test(
        "links outside the closed set, or with a wrong value, read as no command",
        .tags(.negative),
        arguments: [
            "nookbar://show?seconds=abc", "nookbar://approve?command=x", "nookbar://toggle?zone=bogus",
            "nookbar://profile?id=not-a-uuid", "nookbar://toggle?zone=visible", "nookbar://profile",
            "nookbar://profile?name=%20", "nookbar://toggle/extra", "https://toggle", "nookbar://remove",
            "nookbar://export", "nookbar://rule?run=1",
        ]
    )
    func invalidLinks(link: String) {
        #expect(read(link) == nil)
    }

    @Test("Settings › Rules lists ten links for two profiles, in R10's order, each reading back as its command (R10.c)")
    func listedLinks() throws {
        let work = try #require(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        let home = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002"))
        let listed = Command.listed(profiles: [work, home])
        #expect(
            listed.compactMap(\.link) == [
                "nookbar://toggle", "nookbar://toggle?zone=always-hidden", "nookbar://show?zone=hidden&seconds=10",
                "nookbar://hide", "nookbar://bar", "nookbar://search", "nookbar://settings?section=rules",
                "nookbar://focus", "nookbar://profile?id=6F9619FF-8B86-D011-B42D-00C04FC964FF",
                "nookbar://profile?id=00000000-0000-4000-8000-000000000002",
            ])
        for command in listed {
            let link = try #require(command.link)
            #expect(read(link) == command, "\(link)")
        }
    }

    @Test("commands only AppleScript or Shortcuts send have no link, and none is listed", .tags(.negative))
    func noLinkForScriptCommands() {
        #expect(Command.clickItem(name: "Wi-Fi", secondary: false).link == nil)
        #expect(Command.listItems.link == nil)
        #expect(!Command.listed(profiles: []).contains { $0.kind == .clickItem || $0.kind == .listItems })
        #expect(Command.switchProfile(.name("Café & Work")).link.flatMap(read) == .switchProfile(.name("Café & Work")))
    }

    @Test("the command set is closed: it names no command that removes, edits, runs or exports anything")
    func closedSet() throws {
        #expect(
            Command.Kind.allCases == [
                .toggle, .show, .hide, .bar, .search, .settings, .focus, .profile, .clickItem, .listItems,
            ])
        #expect(try #require(read("nookbar://show?zone=hidden")).kind == .show)
        #expect(Command.clickItem(name: "Wi-Fi", secondary: true).kind == .clickItem)
        #expect(Command.openSettings(.about).kind == .settings)
    }
}

@Suite("Name matching")
struct NameMatchTests {
    private let profiles = [(id: 1, name: "Work"), (id: 2, name: "Workshop")]

    @Test("an exact match beats a prefix, ignoring case")
    func exactBeatsPrefix() {
        #expect(NameMatch.choose("work", among: profiles) == 1)
        #expect(NameMatch.choose("works", among: profiles) == 2)
    }

    @Test("two prefix matches, a blank name or no match choose nothing", .tags(.negative))
    func ambiguousChoosesNothing() {
        #expect(NameMatch.choose("Wor", among: profiles) == nil)
        #expect(NameMatch.choose("  ", among: profiles) == nil)
        #expect(NameMatch.choose("Home", among: profiles) == nil)
        #expect(NameMatch.choose("work", among: [(id: 1, name: "Work"), (id: 2, name: "WORK")]) == nil)
    }

    @Test("diacritics do not count, and đ is d")
    func diacritics() {
        #expect(NameMatch.choose("dong", among: [(id: 1, name: "Đồng hồ"), (id: 2, name: "Pin")]) == 1)
        #expect(NameMatch.choose("cafe", among: [(id: 1, name: "Café")]) == 1)
    }
}
