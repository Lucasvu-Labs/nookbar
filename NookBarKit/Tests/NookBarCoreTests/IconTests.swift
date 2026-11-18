import Foundation
import NookBarCore
import Testing

/// What a click on NookBar's icon does (HIDE-02, R2).
@Suite("Icon click")
struct IconClickTests {
    @Test("a plain left click toggles Hidden, and an Option-click toggles Always hidden")
    func leftClicks() {
        #expect(IconClick.action(button: .left, option: false, control: false) == .toggleHidden)
        #expect(IconClick.action(button: .left, option: true, control: false) == .toggleAlwaysHidden)
    }

    @Test("a right click, or a left click with Control, opens the menu and toggles nothing", .tags(.negative))
    func menuClicks() {
        #expect(IconClick.action(button: .right, option: false, control: false) == .openMenu)
        #expect(IconClick.action(button: .left, option: false, control: true) == .openMenu)
        #expect(IconClick.action(button: .left, option: true, control: true) == .openMenu)
        #expect(IconClick.action(button: .right, option: true, control: false) == .openMenu)
    }
}

/// How NookBar draws its icon (HIDE-26, HIDE-28, R10).
@Suite("Icon style")
struct IconStyleTests {
    @Test("NookBar's logo by default, and eleven SF Symbols, of which only the chevron turns")
    func styles() {
        #expect(IconStyle.default == .nookBar)
        #expect(
            IconStyle.allCases.map(\.symbolName) == [
                nil, "chevron.left", "ellipsis", "line.3.horizontal", "sparkles", "circle.grid.2x1.fill",
                "bolt.fill", "flame.fill", "star.fill", "moon.stars.fill", "wand.and.sparkles", "cat.fill",
            ])
        #expect(IconStyle.allCases.filter(\.turns) == [.chevron])
    }

    @Test("a style is saved by name, and an unknown name reads as the logo", .tags(.negative))
    func codable() throws {
        let data = try JSONEncoder().encode([IconStyle.ellipsis])
        #expect(String(decoding: data, as: UTF8.self) == #"["ellipsis"]"#)
        #expect(try JSONDecoder().decode([IconStyle].self, from: data) == [.ellipsis])
        #expect(try JSONDecoder().decode([IconStyle].self, from: Data(#"["bogus"]"#.utf8)) == [.nookBar])
        #expect(try JSONDecoder().decode([IconStyle].self, from: Data(#"["nookbar"]"#.utf8)) == [.nookBar])
    }
}
