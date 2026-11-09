import ApplicationServices
import Foundation
import NookBarScannerInterface
import NookBarScanning
import Testing

/// An app's menu bar for the menus' read: the frames of its menus, or an error.
private final class FakeMenus: AccessibilityReading {
    typealias Element = Int

    var trusted = true
    /// The menus' frames by element; element 0 is the menu bar.
    var menus: AccessibilityAnswer<[ElementFrame]> = .value([])
    private(set) var menuBarReads = 0

    func isTrusted() -> Bool {
        trusted
    }

    func extrasBar(of processIdentifier: Int32) -> AccessibilityAnswer<Int> {
        .error(.noValue)
    }

    func menuBar(of processIdentifier: Int32) -> AccessibilityAnswer<Int> {
        menuBarReads += 1
        switch menus {
        case .value: return .value(0)
        case .error(let error): return .error(error)
        }
    }

    func children(of bar: Int) -> AccessibilityAnswer<[Int]> {
        switch menus {
        case .value(let frames): .value(frames.indices.map { $0 + 1 })
        case .error(let error): .error(error)
        }
    }

    func attributes(of element: Int) -> AccessibilityAnswer<ElementAttributes> {
        guard case .value(let frames) = menus, element >= 1, element <= frames.count else { return .error(.failure) }
        return .value(ElementAttributes(frame: frames[element - 1]))
    }
}

@Suite("App menus read")
struct AppMenusReadTests {
    @Test("the menus' right edge is the largest right edge of the app's menus (R8)")
    func rightEdge() {
        let reader = FakeMenus()
        reader.menus = .value([
            ElementFrame(x: 0, y: 0, width: 40, height: 30), ElementFrame(x: 40, y: 0, width: 80, height: 30),
            ElementFrame(x: 620, y: 0, width: 80, height: 30), ElementFrame(x: 120, y: 0, width: 60, height: 30),
        ])
        let read = AppMenusRead(reader: reader).read(42)
        #expect(read.trusted)
        #expect(read.menusEnd == 700)
    }

    @Test("an untrusted service reads nothing", .tags(.negative))
    func untrusted() {
        let reader = FakeMenus()
        reader.trusted = false
        let read = AppMenusRead(reader: reader).read(42)
        #expect(!read.trusted)
        #expect(read.menusEnd == nil)
        #expect(reader.menuBarReads == 0)
    }

    @Test("an app without a menu bar, or whose menus have no width, has no menus' end", .tags(.negative))
    func noMenus() {
        let reader = FakeMenus()
        reader.menus = .error(.noValue)
        #expect(AppMenusRead(reader: reader).read(42).menusEnd == nil)
        reader.menus = .value([ElementFrame(x: 900, y: 0, width: 0, height: 30)])
        #expect(AppMenusRead(reader: reader).read(42).menusEnd == nil)
    }
}
