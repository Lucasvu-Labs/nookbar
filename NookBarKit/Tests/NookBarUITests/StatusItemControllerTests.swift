import AppKit
import NookBarCore
import QuartzCore
import Testing

@testable import NookBarUI

/// Clicks on NookBar's icon and the way it is drawn (HIDE-02, HIDE-26, HIDE-28, R2, R10). No test makes a real status
/// item: they use a plain button.
@Suite("Status item clicks and styles")
struct StatusItemControllerTests {
    private func event(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0)
    }

    @Test("a left click toggles Hidden, an Option-click Always hidden")
    func leftClicks() {
        #expect(StatusItemController.action(for: event(.leftMouseUp)) == .toggleHidden)
        #expect(StatusItemController.action(for: event(.leftMouseUp, .option)) == .toggleAlwaysHidden)
    }

    @Test(
        "a click NookBar posted itself, carrying its tag, is ignored; an untagged one is not (R7.b)", .tags(.negative))
    func taggedClicks() {
        let tagged = event(.leftMouseUp)
        #expect(StatusItemController.action(for: tagged, isTagged: { $0 === tagged }) == nil)
        #expect(StatusItemController.action(for: event(.rightMouseUp), isTagged: { _ in true }) == nil)
        #expect(StatusItemController.action(for: event(.leftMouseUp), isTagged: { _ in false }) == .toggleHidden)
    }

    @Test("a right click or a Control-click opens the menu", .tags(.negative))
    func menuClicks() {
        #expect(StatusItemController.action(for: event(.rightMouseUp)) == .openMenu)
        #expect(StatusItemController.action(for: event(.leftMouseUp, .control)) == .openMenu)
    }

    /// On macOS 27.2 the click that Control Center forwards to the icon came without Option (SPEC-FURL-2026-11-13-001).
    @Test("Option held as the action runs counts though macOS 27.2's event lacks it (R1.a, R1.b)")
    func optionHeldWithoutTheEventsFlag() {
        #expect(StatusItemController.action(for: event(.leftMouseUp), held: .option) == .toggleAlwaysHidden)
        #expect(StatusItemController.action(for: nil, held: .option) == .toggleAlwaysHidden)
        #expect(StatusItemController.action(for: event(.leftMouseUp, .option), held: []) == .toggleAlwaysHidden)
        #expect(StatusItemController.action(for: event(.leftMouseUp), held: []) == .toggleHidden)
        #expect(StatusItemController.action(for: nil, held: []) == .toggleHidden)
    }

    @Test("Option held keeps the tag, hidden icon, Control and right-click rules (R1.c, R1.d)", .tags(.negative))
    func heldKeysKeepTheOtherRules() {
        let tagged = event(.leftMouseUp)
        #expect(StatusItemController.action(for: tagged, held: .option, isTagged: { $0 === tagged }) == nil)
        #expect(StatusItemController.action(for: event(.leftMouseUp), held: .option, hidden: true) == nil)
        #expect(StatusItemController.action(for: event(.leftMouseUp), held: [.option, .control]) == .openMenu)
        #expect(StatusItemController.action(for: event(.leftMouseUp, .option), held: .control) == .openMenu)
        #expect(StatusItemController.action(for: event(.rightMouseUp), held: .option) == .openMenu)
    }

    @Test("NookBar's logo by default, an SF Symbol for the other styles, the chevron in a view that turns")
    func styles() throws {
        let logo = NSImage(size: NSSize(width: 18, height: 18))
        let button = NSButton()
        #expect(StatusItemController.apply(.nookBar, to: button, logo: logo) == nil)
        #expect(button.image === logo)
        #expect(StatusItemController.apply(.ellipsis, to: button, logo: logo) == nil)
        #expect(button.image != nil && button.image !== logo)
        #expect(button.image?.isTemplate == true)
        let chevron = try #require(StatusItemController.apply(.chevron, to: button, logo: logo))
        #expect(button.image == nil)
        #expect(chevron.superview === button)
        #expect(chevron.hitTest(NSPoint(x: 5, y: 5)) == nil)
        #expect(StatusItemController.apply(.sparkles, to: button, logo: logo) == nil)
        #expect(chevron.superview == nil)
    }

    @Test("the chevron turns half a turn on a spring as Hidden opens, and back as it closes")
    func turns() throws {
        let chevron = ChevronView()
        chevron.turn(expanded: true, reduceMotion: false)
        let animation = try #require(chevron.symbol.animation(forKey: "turn") as? CASpringAnimation)
        #expect(animation.keyPath == "transform.rotation.z")
        #expect(animation.stiffness == 250)
        #expect(animation.damping == 18)
        #expect(animation.mass == 0.8)
        #expect(animation.toValue as? Double == .pi)
        #expect(chevron.symbol.value(forKeyPath: "transform.rotation.z") as? Double == .pi)
        chevron.turn(expanded: false, reduceMotion: false)
        #expect(chevron.symbol.value(forKeyPath: "transform.rotation.z") as? Double == 0)
    }

    @Test("a chevron drawn while Hidden shows starts turned, with no animation")
    func chevronStartsTurned() throws {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        let chevron = try #require(StatusItemController.apply(.chevron, to: button, logo: nil, expanded: true))
        #expect(chevron.symbol.value(forKeyPath: "transform.rotation.z") as? Double == .pi)
        #expect(chevron.symbol.animation(forKey: "turn") == nil)
    }

    @Test("with Reduce Motion on, the chevron is set at once", .tags(.negative))
    func reduceMotion() {
        let chevron = ChevronView()
        chevron.turn(expanded: true, reduceMotion: true)
        #expect(chevron.symbol.animation(forKey: "turn") == nil)
        #expect(chevron.symbol.value(forKeyPath: "transform.rotation.z") as? Double == .pi)
    }
}

/// Copy Diagnostics' Copied goes back after its time, on the main thread (U5).
@Suite("Copy Diagnostics timing")
struct AboutModelTimingTests {
    nonisolated private final class Threads: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Bool] = []
        func append(_ value: Bool) { lock.withLock { values.append(value) } }
        var all: [Bool] { lock.withLock { values } }
    }

    @Test("Copied goes back after a real sleep, and the change happens on the main thread")
    func copiedOnMainThread() async {
        let about = AboutModel(
            version: "0.1 (7)", setAside: nil, diagnostics: { "NookBar" }, copier: FakeCopier(),
            dataFolder: FakeDataFolder(), logs: FakeLogs(), copiedFor: .milliseconds(20))
        about.copyDiagnostics()
        #expect(about.copied)
        let threads = Threads()
        withObservationTracking {
            _ = about.copied
        } onChange: {
            threads.append(Thread.isMainThread)
        }
        let end = Date().addingTimeInterval(1)
        while about.copied && Date() < end {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(!about.copied)
        #expect(threads.all == [true])
    }
}
