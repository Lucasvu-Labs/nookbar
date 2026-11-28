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
        for style in IconStyle.allCases where style.symbolName != nil && !style.turns {
            #expect(StatusItemController.apply(style, to: button, logo: logo) == nil)
            #expect(button.image?.isTemplate == true)
        }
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

    @Test("R5: the icon pulses only when Hidden opens or closes, and never with Reduce Motion")
    func iconPulsesOnlyWhenHiddenChanges() {
        // R5.b: Hidden opens.
        #expect(StatusItemController.motion(wasExpanded: false, expanded: true, reduceMotion: false) == (true, true))
        #expect(StatusItemController.motion(wasExpanded: true, expanded: false, reduceMotion: false) == (true, true))
        // R5.a (neg): Always Hidden opens, or a rule holds a zone, while Hidden stays as it was.
        #expect(StatusItemController.motion(wasExpanded: true, expanded: true, reduceMotion: false).pulse == false)
        #expect(StatusItemController.motion(wasExpanded: false, expanded: false, reduceMotion: false).pulse == false)
        #expect(StatusItemController.motion(wasExpanded: false, expanded: true, reduceMotion: true) == (false, false))
    }

    @Test("R5: the logo's pulse is a center-pivoted spring, and the chevron pulses only when told to")
    func pulseSprings() throws {
        let logo = NSImage(size: NSSize(width: 18, height: 18))
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        _ = StatusItemController.apply(.nookBar, to: button, logo: logo)
        StatusItemController.pulse(button: button, reduceMotion: false)
        let spring = try #require(button.layer?.animation(forKey: "pulse") as? CASpringAnimation)
        let from = try #require((spring.fromValue as? NSValue)?.caTransform3DValue)
        #expect(abs(from.m11 - 0.84) < 0.0001)
        #expect(abs(from.m41 - 12.0 * (1.0 - 0.84)) < 0.0001)
        StatusItemController.pulse(button: button, reduceMotion: true)
        #expect(button.layer?.animation(forKey: "pulse") == nil)

        let chevron = ChevronView()
        chevron.turn(expanded: true, reduceMotion: false, pulse: false)
        #expect(chevron.symbol.animation(forKey: "turn") != nil)
        #expect(chevron.symbol.animation(forKey: "pulse") == nil)
        chevron.turn(expanded: false, reduceMotion: false, pulse: true)
        #expect(chevron.symbol.animation(forKey: "pulse") != nil)
    }

    @Test("R3.b: makeMenu adds QuickActions and shows Restore Layout only while isUnsettled == true")
    @MainActor
    func quickActionsMenu() throws {
        var events: [String] = []
        let unsettledActions = StatusItemController.QuickActions(
            hiddenShown: true,
            alwaysHiddenShown: false,
            isUnsettled: true,
            canRestore: false,
            toggleHidden: { events.append("hidden") },
            toggleAlwaysHidden: { events.append("always") },
            openSecondaryBar: { events.append("bar") },
            openQuickSearch: { events.append("search") },
            restoreLayout: { events.append("restore") })

        let unsettledMenu = StatusItemController.makeMenu(
            quickActions: unsettledActions, openSettings: {}, quit: {})
        let titles = unsettledMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(titles.contains("Hide Hidden Items"))
        #expect(titles.contains("Show Always Hidden Items"))
        #expect(titles.contains("Secondary Bar"))
        #expect(titles.contains("Quick Search…"))
        #expect(titles.contains("Restore Layout"))
        let restoreDisabled = try #require(unsettledMenu.items.first { $0.title == "Restore Layout" })
        #expect(!restoreDisabled.isEnabled)

        let settledActions = StatusItemController.QuickActions(
            hiddenShown: false,
            alwaysHiddenShown: true,
            isUnsettled: false,
            canRestore: true,
            toggleHidden: { events.append("hidden") },
            toggleAlwaysHidden: { events.append("always") },
            openSecondaryBar: { events.append("bar") },
            openQuickSearch: { events.append("search") })
        let settledMenu = StatusItemController.makeMenu(
            quickActions: settledActions, openSettings: {}, quit: {})
        let settledTitles = settledMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(settledTitles.contains("Show Hidden Items"))
        #expect(settledTitles.contains("Hide Always Hidden Items"))
        #expect(!settledTitles.contains("Restore Layout"))

        let hiddenItem = try #require(settledMenu.items.first { $0.title == "Show Hidden Items" })
        _ = hiddenItem.target?.perform(hiddenItem.action, with: hiddenItem)
        let searchItem = try #require(settledMenu.items.first { $0.title == "Quick Search…" })
        _ = searchItem.target?.perform(searchItem.action, with: searchItem)
        #expect(events == ["hidden", "search"])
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
