import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// NookBar's press shields as their controller lays them (R1, R3, R4 of SPEC-FURL-2026-11-24-002), on recorders, and
/// the real panel built without being shown.
@MainActor
@Suite("Press shield controller")
struct PressShieldControllerTests {
    /// A shield that records what the controller asks of it.
    final class FakeShield: PressShieldHosting {
        private(set) var placed: [ScreenRect] = []
        private(set) var shows = 0
        private(set) var hides = 0
        private(set) var closes = 0
        private(set) var isShown = false

        func place(_ rect: ScreenRect) { placed.append(rect) }
        func show() {
            shows += 1
            isShown = true
        }
        func hide() {
            hides += 1
            isShown = false
        }
        func close() {
            closes += 1
            isShown = false
        }
    }

    /// The controller on facts the test changes, with the shields it made and the changes it told.
    final class Rig {
        var facts: PressShield.Facts
        private(set) var made: [FakeShield] = []
        private(set) var told: [[ControlItem: ScreenRect]] = []
        private(set) var controller: PressShieldController!

        init(_ facts: PressShield.Facts) {
            self.facts = facts
            controller = PressShieldController(
                facts: { [unowned self] in self.facts }, displays: { [Rig.lg] },
                makeShield: { [unowned self] in
                    let shield = FakeShield()
                    self.made.append(shield)
                    return shield
                })
            controller.onChange = { [unowned self] in self.told.append($0) }
        }

        /// The 2560 × 1440 main display with a 30 pt menu bar, in AppKit's coordinates.
        static let lg = DisplayMetrics(
            frame: ScreenRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: ScreenRect(x: 0, y: 0, width: 2560, height: 1410))
    }

    private static func item(x: Double, width: Double, drawn: Bool = true) -> ControlFrame {
        ControlFrame(frame: ScreenRect(x: x, y: 1410, width: width, height: 30), drawn: drawn, visible: true)
    }

    /// Hidden collapsed on the main display: its extension's window holds the bar from x 1381 to the icon at x 2097.
    private static func collapsed() -> PressShield.Facts {
        PressShield.Facts(
            frames: [
                .icon: item(x: 2097, width: 38),
                .hiddenExtension: item(x: 1381, width: 716),
                .hiddenDivider: item(x: 165, width: 1216, drawn: false),
            ],
            lengths: [.icon: 22, .hiddenExtension: 700, .hiddenDivider: 1200],
            settled: true, setAside: [])
    }

    private static let overExtension = ScreenRect(x: 1377, y: 1410, width: 720, height: 30)

    @Test("R1.a: a settled collapse lays one shield over the long item's window, once")
    func laysTheShield() {
        let rig = Rig(Self.collapsed())
        rig.controller.update()
        #expect(rig.made.count == 1)
        #expect(rig.made.first?.placed == [Self.overExtension])
        #expect(rig.made.first?.isShown == true)
        #expect(rig.controller.covered == [.hiddenExtension: Self.overExtension])
        #expect(rig.told == [[.hiddenExtension: Self.overExtension]])
        rig.controller.update()
        #expect(rig.made.first?.placed.count == 1)
        #expect(rig.made.first?.shows == 1)
        #expect(rig.told.count == 1)
    }

    @Test("R3.a, R3.b: the shield goes when a change begins and comes back over the new frame, on the same panel")
    func followsAChange() {
        let rig = Rig(Self.collapsed())
        rig.controller.update()
        rig.facts.settled = false
        rig.controller.update()
        #expect(rig.made.first?.isShown == false)
        #expect(rig.made.first?.hides == 1)
        #expect(rig.controller.covered.isEmpty)
        rig.facts.settled = true
        rig.facts.frames[.icon] = Self.item(x: 2063, width: 38)
        rig.facts.frames[.hiddenExtension] = Self.item(x: 1347, width: 716)
        rig.controller.update()
        let moved = ScreenRect(x: 1343, y: 1410, width: 720, height: 30)
        #expect(rig.made.count == 1)
        #expect(rig.made.first?.placed == [Self.overExtension, moved])
        #expect(rig.made.first?.isShown == true)
        #expect(rig.told == [[.hiddenExtension: Self.overExtension], [:], [.hiddenExtension: moved]])
    }

    @Test("R3: a window that moves while its shield is up moves the shield without hiding it")
    func followsAMove() {
        let rig = Rig(Self.collapsed())
        rig.controller.update()
        rig.facts.frames[.icon] = Self.item(x: 2063, width: 38)
        rig.facts.frames[.hiddenExtension] = Self.item(x: 1347, width: 716)
        rig.controller.update()
        #expect(rig.made.first?.placed.last == ScreenRect(x: 1343, y: 1410, width: 720, height: 30))
        #expect(rig.made.first?.hides == 0)
        #expect(rig.made.first?.isShown == true)
    }

    @Test("R1.c, R2.a: each long item has its own shield, and showing every zone takes them all off")
    func oneShieldPerLongItem() {
        var facts = Self.collapsed()
        facts.frames[.hiddenDivider] = Self.item(x: 165, width: 1216)
        let rig = Rig(facts)
        rig.controller.update()
        #expect(rig.made.count == 2)
        #expect(rig.controller.covered.count == 2)
        rig.facts.frames[.hiddenExtension] = Self.item(x: 2081, width: 16)
        rig.facts.frames[.hiddenDivider] = Self.item(x: 2056, width: 25)
        rig.facts.lengths = [.icon: 22, .hiddenExtension: 0, .hiddenDivider: 9]
        rig.controller.update()
        #expect(rig.made.allSatisfy { !$0.isShown })
        #expect(rig.controller.covered.isEmpty)
    }

    @Test("R3.c: stopping closes every shield, and nothing is laid afterwards", .tags(.negative))
    func stopCloses() {
        let rig = Rig(Self.collapsed())
        rig.controller.update()
        rig.controller.stop()
        #expect(rig.made.first?.closes == 1)
        #expect(rig.controller.covered.isEmpty)
        rig.controller.update()
        #expect(rig.made.count == 1)
        #expect(rig.made.first?.shows == 1)
    }

    @Test(
        "R4, D1: the panel is transparent, takes the mouse on purpose, sits at the level it is given and never becomes key"
    )
    func panelKind() {
        let panel = PressShieldPanel(level: 25)
        #expect(!panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.level.rawValue == 25)
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]))
        #expect(!panel.isOpaque)
        #expect(panel.backgroundColor == .clear)
        #expect(!panel.hasShadow)
        #expect(!panel.hidesOnDeactivate)
        #expect(!panel.isMovable)
        #expect(!panel.isAccessibilityElement())
        #expect(!panel.isVisible)
        #expect(panel.contentView is PressShieldView)
        #expect(panel.contentView?.acceptsFirstMouse(for: nil) == true)
    }

    @Test("R1.a: placing the panel gives it the shield's frame without showing it")
    func panelPlace() {
        let panel = PressShieldPanel(level: 25)
        panel.place(Self.overExtension)
        #expect(ScreenRect(panel.frame) == Self.overExtension)
        #expect(!panel.isVisible)
    }
}
