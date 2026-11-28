import AppKit
import NookBarCore
import QuartzCore

/// NookBar's icon in the menu bar: a click toggles Hidden, an Option-click Always hidden, and a right click or a
/// Control-click opens its menu (HIDE-02); it draws the style the user picked (HIDE-26), and the chevron turns as Hidden
/// opens (HIDE-28).
public final class StatusItemController: NSObject {
    /// Where macOS keeps the item's position: the icon's autosave name.
    public static let autosaveName = StatusBarItem.autosaveName(of: .icon, suffix: "")

    private let item: NSStatusItem
    private let openSettings: () -> Void
    private let quit: () -> Void
    /// Whether Accessibility is missing, so that the menu starts with Allow Accessibility… (PERM-10).
    private let accessibilityMissing: () -> Bool
    /// Opens Settings at Permissions.
    private let allowAccessibility: () -> Void
    /// Whether an event is one NookBar posted itself, which a click ignores (HIDE-29).
    private let isTagged: (NSEvent) -> Bool
    private let logo: NSImage?
    /// What a click asks for, unless it opens the menu; the composition root sets it to the zones' click.
    public var onClick: (IconClick.Action) -> Void
    public struct QuickActions {
        public var hiddenShown: Bool
        public var alwaysHiddenShown: Bool
        public var isUnsettled: Bool
        public var canRestore: Bool
        public var toggleHidden: () -> Void
        public var toggleAlwaysHidden: () -> Void
        public var openSecondaryBar: () -> Void
        public var openQuickSearch: () -> Void
        public var restoreLayout: () -> Void

        public init(
            hiddenShown: Bool,
            alwaysHiddenShown: Bool,
            isUnsettled: Bool = false,
            canRestore: Bool = true,
            toggleHidden: @escaping () -> Void,
            toggleAlwaysHidden: @escaping () -> Void,
            openSecondaryBar: @escaping () -> Void,
            openQuickSearch: @escaping () -> Void,
            restoreLayout: @escaping () -> Void = {}
        ) {
            self.hiddenShown = hiddenShown
            self.alwaysHiddenShown = alwaysHiddenShown
            self.isUnsettled = isUnsettled
            self.canRestore = canRestore
            self.toggleHidden = toggleHidden
            self.toggleAlwaysHidden = toggleAlwaysHidden
            self.openSecondaryBar = openSecondaryBar
            self.openQuickSearch = openQuickSearch
            self.restoreLayout = restoreLayout
        }
    }

    /// The profiles the menu lists, read as it opens (R2.j of slice 8); nil lists none.
    public var profileMenu: () -> ProfileMenu? = { nil }
    public var quickActions: () -> QuickActions? = { nil }
    private var chevron: ChevronView?
    /// The style the user picked, drawn again when the icon shows after it was hidden.
    private var style: IconStyle
    /// Whether the icon is hidden (HIDE-11, R11 of slice 7): its item is 0 pt long, with no image and no click.
    public private(set) var isHidden = false
    /// Whether Hidden shows, so that a chevron drawn later starts at the right angle.
    private var expanded = false
    /// The icon as `ZonesController` reads it.
    public let host: StatusBarItem

    public init(
        image: NSImage?, style: IconStyle = .default, nameSuffix: String = "",
        openSettings: @escaping () -> Void, quit: @escaping () -> Void,
        onClick: @escaping (IconClick.Action) -> Void = { _ in },
        accessibilityMissing: @escaping () -> Bool = { false }, allowAccessibility: @escaping () -> Void = {},
        isTagged: @escaping (NSEvent) -> Bool = { _ in false }
    ) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = StatusBarItem.autosaveName(of: .icon, suffix: nameSuffix)
        logo = image
        self.onClick = onClick
        self.openSettings = openSettings
        self.quit = quit
        self.accessibilityMissing = accessibilityMissing
        self.allowAccessibility = allowAccessibility
        self.isTagged = isTagged
        self.style = style
        host = StatusBarItem(icon: item)
        super.init()
        if let button = item.button {
            Self.configure(button, image: image)
            // No `item.menu`: it would take every click. The menu opens on a right click or a Control-click (R2).
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        setStyle(style)
    }

    /// The icon's image, its label for VoiceOver, and the accessibility identifier by which NookBar finds its own icon
    /// in a reading of the menu bar (HIDE-33, BAR-16).
    /// Whether the menu bar's items are white, as the icon's button draws in the bar, or the app's look without one: the
    /// style's contrast check and its materials follow it (R5, Q4, Q12 of slice 11).
    public var barIsDark: Bool {
        let appearance = item.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func configure(_ button: NSButton, image: NSImage?) {
        image?.isTemplate = true
        button.image = image
        button.setAccessibilityLabel("NookBar")
        button.setAccessibilityIdentifier(ControlItem.icon.identifier)
    }

    /// Settings… (⌘,) and Quit NookBar (⌘Q), after Allow Accessibility… while Accessibility is missing (PERM-10),
    /// quick actions (`SPEC-001` R3), and the profiles, the one in use checked, with Focus Mode and Clean Setup (R2.j of slice 8).
    public static func makeMenu(
        allowAccessibility: (() -> Void)? = nil, quickActions: QuickActions? = nil, profiles: ProfileMenu? = nil,
        openSettings: @escaping () -> Void, quit: @escaping () -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let allowAccessibility {
            menu.addItem(
                MenuAction.item(
                    title: String(localized: "Allow Accessibility…", bundle: .module), keyEquivalent: "",
                    handler: allowAccessibility))
            menu.addItem(.separator())
        }
        if let quickActions {
            menu.addItem(
                MenuAction.item(
                    title: quickActions.hiddenShown
                        ? String(localized: "Hide Hidden Items", bundle: .module)
                        : String(localized: "Show Hidden Items", bundle: .module),
                    keyEquivalent: "",
                    handler: quickActions.toggleHidden))
            menu.addItem(
                MenuAction.item(
                    title: quickActions.alwaysHiddenShown
                        ? String(localized: "Hide Always Hidden Items", bundle: .module)
                        : String(localized: "Show Always Hidden Items", bundle: .module),
                    keyEquivalent: "",
                    handler: quickActions.toggleAlwaysHidden))
            menu.addItem(
                MenuAction.item(
                    title: String(localized: "Secondary Bar", bundle: .module),
                    keyEquivalent: "",
                    handler: quickActions.openSecondaryBar))
            menu.addItem(
                MenuAction.item(
                    title: String(localized: "Quick Search…", bundle: .module),
                    keyEquivalent: "",
                    handler: quickActions.openQuickSearch))
            if quickActions.isUnsettled {
                let restore = MenuAction.item(
                    title: String(localized: "Restore Layout", bundle: .module),
                    keyEquivalent: "",
                    handler: quickActions.restoreLayout)
                restore.isEnabled = quickActions.canRestore
                menu.addItem(restore)
            }
            menu.addItem(.separator())
        }
        if let profiles {
            for entry in profiles.entries {
                let item = MenuAction.item(title: entry.name, keyEquivalent: "") { profiles.choose(entry.id) }
                item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
                item.state = entry.active ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
            let focus = MenuAction.item(
                title: String(localized: "Focus Mode", bundle: .module), keyEquivalent: "",
                handler: profiles.toggleFocusMode)
            focus.state = profiles.mode == .focusMode ? .on : .off
            menu.addItem(focus)
            menu.addItem(
                MenuAction.item(
                    title: profiles.mode == .cleanSetup
                        ? String(localized: "End Clean Setup", bundle: .module)
                        : String(localized: "Clean Setup", bundle: .module),
                    keyEquivalent: "", handler: profiles.cleanSetup))
            menu.addItem(.separator())
        }
        menu.addItem(
            MenuAction.item(
                title: String(localized: "Settings…", bundle: .module),
                keyEquivalent: ",",
                handler: openSettings
            )
        )
        menu.addItem(.separator())
        menu.addItem(
            MenuAction.item(
                title: String(localized: "Quit NookBar", bundle: .module), keyEquivalent: "q", handler: quit)
        )
        return menu
    }

    /// What a click asks for (R2): the button from the event AppKit delivers it with, and Option or Control from that
    /// event or from `held`, the keys held as the action runs, since on macOS 27.2 an Option-click on the icon reached
    /// NookBar as a plain click (SPEC-FURL-2026-11-13-001). Nil for an event NookBar posted itself, which it ignores
    /// whatever keys are held (HIDE-29).
    static func action(
        for event: NSEvent?, held: NSEvent.ModifierFlags = [], isTagged: (NSEvent) -> Bool = { _ in false },
        hidden: Bool = false
    ) -> IconClick.Action? {
        guard !hidden else { return nil }
        if let event, isTagged(event) {
            return nil
        }
        let right = event.map { [.rightMouseUp, .rightMouseDown].contains($0.type) } ?? false
        let flags = held.union(event?.modifierFlags ?? [])
        return IconClick.action(
            button: right ? .right : .left, option: flags.contains(.option), control: flags.contains(.control))
    }

    @objc private func clicked(_ sender: Any?) {
        guard
            let action = Self.action(
                for: NSApplication.shared.currentEvent, held: NSEvent.modifierFlags, isTagged: isTagged,
                hidden: isHidden)
        else { return }
        guard action == .openMenu else {
            onClick(action)
            return
        }
        // Made anew and lent to the item for one click, so that AppKit opens it as it opens a status item's menu, with
        // Allow Accessibility… only while Accessibility is missing.
        item.menu = Self.makeMenu(
            allowAccessibility: accessibilityMissing() ? allowAccessibility : nil,
            quickActions: quickActions(),
            profiles: profileMenu(),
            openSettings: openSettings, quit: quit)
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Draws `style` on `button` (R10): NookBar's logo or an SF Symbol as the button's image, or the chevron in a view
    /// that can turn, which it returns.
    @discardableResult
    static func apply(_ style: IconStyle, to button: NSButton, logo: NSImage?, expanded: Bool = false) -> ChevronView? {
        for view in button.subviews where view is ChevronView {
            view.removeFromSuperview()
        }
        switch style {
        case .nookBar:
            logo?.isTemplate = true
            button.image = logo
            return nil
        case .chevron:
            button.image = nil
            let chevron = ChevronView()
            chevron.frame = button.bounds
            chevron.autoresizingMask = [.width, .height]
            button.addSubview(chevron)
            if expanded {
                chevron.turn(expanded: true, reduceMotion: true)
            }
            return chevron
        default:
            let image = style.symbolName.flatMap {
                NSImage(systemSymbolName: $0, accessibilityDescription: "NookBar")
            }
            image?.isTemplate = true
            button.image = image
            return nil
        }
    }

    /// The length the icon's item takes for `hidden`, its button drawn to match (HIDE-11, R11 of slice 7).
    @discardableResult
    static func applyHidden(_ hidden: Bool, to button: NSButton, style: IconStyle, logo: NSImage?) -> Double {
        guard !hidden else {
            for view in button.subviews where view is ChevronView {
                view.removeFromSuperview()
            }
            button.image = nil
            button.isEnabled = false
            return 0
        }
        button.isEnabled = true
        apply(style, to: button, logo: logo)
        return Double(NSStatusItem.squareLength)
    }

    /// Hides or shows the icon (HIDE-11, R11 of slice 7). It stays on: NookBar never turns its own items off, so its
    /// place and the zones' order hold (ADR-FURL-2026-11-25-002).
    public func setHidden(_ hidden: Bool) {
        guard hidden != isHidden, let button = item.button else { return }
        isHidden = hidden
        item.length = CGFloat(Self.applyHidden(hidden, to: button, style: style, logo: logo))
        chevron = hidden ? nil : button.subviews.compactMap { $0 as? ChevronView }.first
        if !hidden {
            chevron?.turn(expanded: expanded, reduceMotion: true)
        }
    }

    /// Draws the style the user picked.
    public func setStyle(_ style: IconStyle) {
        self.style = style
        guard let button = item.button, !isHidden else { return }
        chevron = Self.apply(style, to: button, logo: logo, expanded: expanded)
    }

    /// What the icon does as the zones change, from whether Hidden was shown, is shown now and Reduce Motion: whether the
    /// chevron's turn animates, and whether the icon pulses (HIDE-28, R5 of SPEC-FURL-2026-11-28-001).
    static func motion(wasExpanded: Bool, expanded: Bool, reduceMotion: Bool) -> (turnAnimated: Bool, pulse: Bool) {
        (!reduceMotion, !reduceMotion && wasExpanded != expanded)
    }

    /// Turns the chevron (or pulses NookBar's logo / SF Symbol on a spring) as Hidden opens or closes (HIDE-28, R6).
    public func turn(expanded: Bool, reduceMotion: Bool) {
        let motion = Self.motion(wasExpanded: self.expanded, expanded: expanded, reduceMotion: reduceMotion)
        self.expanded = expanded
        guard !isHidden else { return }
        if let chevron {
            chevron.turn(expanded: expanded, reduceMotion: !motion.turnAnimated, pulse: motion.pulse)
        } else if motion.pulse, let button = item.button {
            Self.pulse(button: button, reduceMotion: false)
        }
    }

    static func pulse(button: NSButton, reduceMotion: Bool) {
        button.wantsLayer = true
        guard let layer = button.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        CATransaction.commit()
        guard !reduceMotion else {
            layer.removeAnimation(forKey: "pulse")
            return
        }
        let spring = CASpringAnimation(keyPath: "transform")
        spring.stiffness = 340
        spring.damping = 20
        spring.mass = 0.7
        spring.fromValue = NSValue(caTransform3D: CATransform3D.centeredScale(0.84, in: button.bounds))
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "pulse")
    }

    /// Takes the item out of the menu bar, as NookBar does when it quits.
    public func remove() {
        NSStatusBar.system.removeStatusItem(item)
    }
}

/// The chevron, drawn in a layer that can turn half a turn on a spring (HIDE-28). It lets every click through to the
/// button below it.
final class ChevronView: NSView {
    let symbol = CALayer()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        let host = CALayer()
        layer = host
        wantsLayer = true
        symbol.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        symbol.position = CGPoint(x: bounds.midX, y: bounds.midY)
        symbol.contentsGravity = .resizeAspect
        host.addSublayer(symbol)
        drawSymbol()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        symbol.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        drawSymbol()
    }

    /// The chevron in the label colour of the menu bar's appearance, since a layer does not tint a template image.
    private func drawSymbol() {
        guard let chevron = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil) else { return }
        var picture: CGImage?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                chevron.draw(in: rect)
                NSColor.labelColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        symbol.contents = picture
        symbol.contentsScale = window?.backingScaleFactor ?? 2
    }

    /// Turns to π when Hidden opens and back to 0 as it closes, with a `CASpringAnimation` of stiffness 250, damping 18
    /// and mass 0.8, or at once with Reduce Motion.
    func turn(expanded: Bool, reduceMotion: Bool, pulse: Bool = false) {
        let target = expanded ? Double.pi : 0
        let from = (symbol.presentation() ?? symbol).value(forKeyPath: "transform.rotation.z") as? Double ?? 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        symbol.setValue(target, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        guard !reduceMotion else {
            symbol.removeAnimation(forKey: "turn")
            symbol.removeAnimation(forKey: "pulse")
            return
        }
        let spring = CASpringAnimation(keyPath: "transform.rotation.z")
        spring.stiffness = 250
        spring.damping = 18
        spring.mass = 0.8
        spring.fromValue = from
        spring.toValue = target
        spring.duration = spring.settlingDuration
        symbol.add(spring, forKey: "turn")
        // The pulse only as Hidden opens or closes, not as another zone changes (R5 of SPEC-FURL-2026-11-28-001).
        guard pulse else { return }
        let bounce = CASpringAnimation(keyPath: "transform.scale")
        bounce.stiffness = 320
        bounce.damping = 20
        bounce.mass = 0.7
        bounce.fromValue = 0.90
        bounce.toValue = 1.0
        bounce.duration = bounce.settlingDuration
        symbol.add(bounce, forKey: "pulse")
    }
}

extension CATransform3D {
    /// A scale by `scale` about the middle of `bounds`, for a layer whose anchor point AppKit keeps at its corner, as the
    /// icon's pulse and Quick Search's opening use (ADR-FURL-2026-11-26-007).
    static func centeredScale(_ scale: CGFloat, in bounds: CGRect) -> CATransform3D {
        var transform = CATransform3DMakeTranslation(bounds.midX, bounds.midY, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        return CATransform3DTranslate(transform, -bounds.midX, -bounds.midY, 0)
    }
}
