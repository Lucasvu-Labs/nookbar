import AppKit
import NookBarCore
import QuartzCore

/// What FurlModel needs from the status items, so the model can be tested without touching the real menu bar.
@MainActor
protocol MenuBarControlling: AnyObject {
    var model: FurlModel? { get set }
    var state: ZoneState { get }
    var pinned: Set<MenuBarZone> { get set }
    var scannedControls: [ControlItem: CGRect] { get set }
    var screen: NSScreen? { get }
    var concealedBundleIDs: Set<String> { get }
    func toggle(_ zone: MenuBarZone)
    func show(_ zone: MenuBarZone, animated: Bool)
    func hide(_ zone: MenuBarZone, animated: Bool)
    func revealInstantly(_ zone: MenuBarZone) -> ZoneState
    func restore(_ previous: ZoneState)
    func applyState(animated: Bool)
    func scheduleAutoCollapse()
    func controlFrames() -> [ControlItem: CGRect]
    func appKitControlFrames() -> [ControlItem: CGRect]
    func space(appMenuRightEdge: CGFloat?) -> MenuBarSpace?
    func sync(layout: BarLayout, presentItems: Set<String>)
    func setFurlIconHidden(_ hidden: Bool)
    func handlePointer(_ event: PointerEvent)
    func removeAll()
}

extension MenuBarControlling {
    var concealedBundleIDs: Set<String> { [] }
    func show(_ zone: MenuBarZone) { show(zone, animated: true) }
    func hide(_ zone: MenuBarZone) { hide(zone, animated: true) }
}

/// Furl's own status items: the Furl icon (a chevron), the hidden divider left of it and the always-hidden divider
/// further left, plus spacers and group buttons. A divider hides its zone by growing wider than the screen, which
/// pushes everything left of it out of view (spec section 4.1); it slides with a damped spring (section 4.9).
@MainActor
public final class MenuBarController: NSObject, MenuBarControlling {
    public private(set) var state: ZoneState
    /// Zones a rule keeps open; auto-collapse leaves them alone.
    var pinned: Set<MenuBarZone> = [] {
        didSet { if pinned != oldValue { scheduleAutoCollapse() } }
    }

    weak var model: FurlModel?
    var concealedBundleIDs: Set<String> { concealer.concealedBundleIDs }
    private let concealer: any StatusItemConcealing
    private let master: NSStatusItem
    private let hiddenDivider: NSStatusItem
    private let alwaysHiddenDivider: NSStatusItem
    private let chevron = ChevronView()
    private var spacers: [UUID: NSStatusItem] = [:]
    private var groups: [UUID: NSStatusItem] = [:]
    private var widgets: [UUID: NSStatusItem] = [:]
    private var animations: [ObjectIdentifier: LengthAnimation] = [:]
    private var displayLink: CADisplayLink?
    private var autoCollapseTask: Task<Void, Never>?
    private var hoverTask: Task<Void, Never>?
    private var lastScroll: ContinuousClock.Instant?
    private let spring = SpringCurve()
    private static let animationLength: Double = 0.22

    /// `startExpanded` after a crash, so nothing stays out of view (spec section 4.1).
    init(startExpanded: Bool, concealer: any StatusItemConcealing = NoOpStatusItemConcealer()) {
        state = startExpanded ? .allShown : .collapsed
        self.concealer = concealer
        let bar = NSStatusBar.system
        // macOS puts each new item left of the ones before it: the Furl icon first, then the dividers.
        master = bar.statusItem(withLength: 26)
        hiddenDivider = bar.statusItem(withLength: DividerLength.shown(showsLine: true))
        alwaysHiddenDivider = bar.statusItem(withLength: DividerLength.shown(showsLine: true))
        super.init()
        for (role, item) in [
            (ControlItem.master, master), (.hiddenDivider, hiddenDivider), (.alwaysHiddenDivider, alwaysHiddenDivider),
        ] {
            item.autosaveName = role.autosaveName
            item.button?.setAccessibilityIdentifier(role.accessibilityIdentifier)
        }
        configureMaster()
        configureDivider(hiddenDivider, label: String(localized: "Furl divider: hidden items", bundle: .module))
        configureDivider(
            alwaysHiddenDivider, label: String(localized: "Furl divider: always-hidden items", bundle: .module))
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    // MARK: Zones

    public func toggle(_ zone: MenuBarZone) {
        if state.isShown(zone) { hide(zone) } else { show(zone) }
    }

    public func show(_ zone: MenuBarZone, animated: Bool = true) {
        state.show(zone)
        applyState(animated: animated)
        scheduleAutoCollapse()
    }

    public func hide(_ zone: MenuBarZone, animated: Bool = true) {
        state.hide(zone)
        autoCollapseTask?.cancel()
        applyState(animated: animated)
    }

    /// Shows a zone at once, for a click or a drag that needs its items on screen; returns the state to go back to.
    func revealInstantly(_ zone: MenuBarZone) -> ZoneState {
        let previous = state
        state.show(zone)
        autoCollapseTask?.cancel()
        applyState(animated: false)
        return previous
    }

    func restore(_ previous: ZoneState) {
        state = previous
        applyState(animated: false)
        if state != .collapsed { scheduleAutoCollapse() }
    }

    /// Sets the dividers' lengths for the current state and settings, and updates the system status-item concealer when available.
    func applyState(animated: Bool) {
        if let model {
            let concealed = ConcealedBundlesPlanner.concealedBundleIDs(
                state: state,
                arrangement: model.arrangement,
                items: model.items,
                keepsAllShown: model.keepsAllShown,
                controlsOutOfOrder: model.controlsOutOfOrder
            )
            concealer.apply(concealed: concealed, knownBundles: Set(model.items.map(\.bundleIdentifier)))
        }
        let lengths = targetLengths()
        set(hiddenDivider, to: lengths.hidden, animated: animated)
        set(alwaysHiddenDivider, to: lengths.alwaysHidden, animated: animated)
        let showsLine = model?.settings.showsDividerLines ?? true
        hiddenDivider.button?.image = lengths.hidden < 20 && showsLine ? DividerImage.line(dashed: false) : nil
        alwaysHiddenDivider.button?.image =
            lengths.alwaysHidden < 20 && showsLine && !(model?.arrangement.alwaysHidden.isEmpty ?? true)
            ? DividerImage.line(dashed: true) : nil
        chevron.iconStyle = model?.settings.menuBarIcon ?? .chevron
        let isExpanded =
            concealer.isAvailable
            ? (state.hiddenShown || model?.keepsAllShown == true || model?.controlsOutOfOrder == true)
            : (state.hiddenShown || lengths.hidden < 20)
        chevron.setExpanded(isExpanded, animated: animated)
        master.button?.setAccessibilityValue(
            state.hiddenShown
                ? String(localized: "Hidden items shown", bundle: .module)
                : String(localized: "Hidden items hidden", bundle: .module))
    }

    private func targetLengths() -> (hidden: CGFloat, alwaysHidden: CGFloat) {
        let widest = NSScreen.screens.map(\.frame.width).max() ?? 3_000
        let showsLine = model?.settings.showsDividerLines ?? true
        if concealer.isAvailable {
            let showAlwaysLine = showsLine && !(model?.arrangement.alwaysHidden.isEmpty ?? true)
            return (DividerLength.shown(showsLine: showsLine), DividerLength.shown(showsLine: showAlwaysLine))
        }
        if model?.controlsOutOfOrder == true {
            return (DividerLength.shown(showsLine: showsLine), DividerLength.shown(showsLine: showsLine))
        }
        var effective = state
        if model?.keepsAllShown == true { effective.show(.hidden) }
        var lengths = effective.dividerLengths(widestScreen: widest, showsDividerLine: showsLine)
        // With nothing always hidden, the divider stays thin: macOS adds new items at the far left, and they
        // should land in the hidden zone rather than out of reach.
        if model?.arrangement.alwaysHidden.isEmpty ?? true {
            lengths.alwaysHidden = DividerLength.shown(showsLine: false)
        }
        return lengths
    }

    // MARK: Auto-collapse

    func scheduleAutoCollapse() {
        autoCollapseTask?.cancel()
        guard let model, model.settings.autoCollapses, state != .collapsed else { return }
        let policy = AutoCollapsePolicy(delay: model.settings.autoCollapseDelay)
        autoCollapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(policy.delay))
            while !Task.isCancelled {
                guard let self, let model = self.model else { return }
                let menuOpen = model.services.surroundings.isMenuOpen() || model.isSecondaryBarOpen
                switch policy.decide(pointerInMenuBar: Self.isPointerInMenuBar(), menuOpen: menuOpen) {
                case .collapse:
                    self.collapseUnpinned()
                    return
                case .wait(let seconds):
                    try? await Task.sleep(for: .seconds(seconds))
                }
            }
        }
    }

    private func collapseUnpinned() {
        if !pinned.contains(.alwaysHidden) { state.hide(.alwaysHidden) }
        if !pinned.contains(.hidden), !pinned.contains(.alwaysHidden) { state.hide(.hidden) }
        applyState(animated: true)
    }

    static func isPointerInMenuBar() -> Bool {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.contains { screen in
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            return screen.frame.contains(point) && point.y >= screen.frame.maxY - bar
        }
    }

    // MARK: Pointer (HIDE-03)

    func handlePointer(_ event: PointerEvent) {
        guard let settings = model?.settings else { return }
        switch event {
        case .moved(let point):
            guard settings.showsOnHover, !state.hiddenShown, isInEmptySpace(point) else {
                hoverTask?.cancel()
                hoverTask = nil
                return
            }
            guard hoverTask == nil else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(settings.hoverDelay))
                guard let self, !Task.isCancelled else { return }
                self.hoverTask = nil
                let height = NSScreen.screens.first?.frame.height ?? 0
                let now = Geometry.quartzPoint(fromCocoa: NSEvent.mouseLocation, mainDisplayHeight: height)
                if self.isInEmptySpace(now) { self.show(.hidden) }
            }
        case .clicked(let point):
            guard settings.showsOnClick, isInEmptySpace(point) else { return }
            model?.toggleHiddenFromUser()
        case .scrolled(let point, let deltaY):
            guard settings.showsOnScroll, abs(deltaY) > 1, isInMenuBarRow(point) else { return }
            let now = ContinuousClock.now
            if let lastScroll, now - lastScroll < .milliseconds(400) { return }
            lastScroll = now
            if deltaY > 0 { show(.hidden) } else { hide(.hidden) }
        }
    }

    /// The empty stretch between the frontmost app's menus (or the notch) and the Furl icon.
    private func isInEmptySpace(_ point: CGPoint) -> Bool {
        guard let masterFrame = controlFrames()[.master], isInMenuBarRow(point), point.x < masterFrame.minX - 2 else {
            return false
        }
        let screen = NSScreen.screens.first { $0.frame.minX <= point.x && point.x < $0.frame.maxX }
        var left = model?.appMenuRightEdge ?? screen.map { $0.frame.midX } ?? 0
        if let screen, let notch = ScreenGeometry(screen).notchSpan { left = max(left, notch.upperBound) }
        return point.x > left + 8
    }

    private func isInMenuBarRow(_ point: CGPoint) -> Bool {
        guard let masterFrame = controlFrames()[.master] else { return false }
        return point.y >= masterFrame.minY - 2 && point.y <= masterFrame.maxY + 2
    }

    // MARK: Positions

    /// Where the last scan found Furl's own items.
    var scannedControls: [ControlItem: CGRect] = [:]

    /// Where Furl's own items are, in Quartz coordinates: as the last scan found them, else as AppKit says.
    func controlFrames() -> [ControlItem: CGRect] {
        scannedControls.isEmpty ? appKitControlFrames() : scannedControls
    }

    /// Furl's items as AppKit reports them. Since macOS 26 these are placeholders; the scan checks them.
    func appKitControlFrames() -> [ControlItem: CGRect] {
        let height = NSScreen.screens.first?.frame.height ?? 0
        var frames: [ControlItem: CGRect] = [:]
        let items: [(ControlItem, NSStatusItem)] = [
            (.master, master), (.hiddenDivider, hiddenDivider), (.alwaysHiddenDivider, alwaysHiddenDivider),
        ]
        for (role, item) in items {
            guard let window = item.button?.window else { continue }
            frames[role] = Geometry.quartzRect(fromCocoa: window.frame, mainDisplayHeight: height)
        }
        return frames
    }

    /// The display whose menu bar shows Furl's items.
    var screen: NSScreen? {
        master.button?.window?.screen ?? NSScreen.screens.first
    }

    /// The menu bar room on that display, for the wide-display and crowding rules.
    func space(appMenuRightEdge: CGFloat?) -> MenuBarSpace? {
        guard let screen else { return nil }
        let geometry = ScreenGeometry(screen)
        return MenuBarSpace(screen: geometry, appMenuRightEdge: appMenuRightEdge ?? geometry.frame.minX + 200)
    }

    // MARK: Spacers, groups and the Furl icon

    func sync(layout: BarLayout, presentItems: Set<String>) {
        for (id, item) in spacers where !layout.spacers.contains(where: { $0.id == id }) {
            NSStatusBar.system.removeStatusItem(item)
            spacers[id] = nil
        }
        for spacer in layout.spacers {
            let item =
                spacers[spacer.id]
                ?? {
                    let made = NSStatusBar.system.statusItem(withLength: spacer.width)
                    made.autosaveName = "FurlSpacer-\(spacer.id.uuidString)"
                    made.button?.setAccessibilityLabel(String(localized: "Furl spacer", bundle: .module))
                    return made
                }()
            item.length = spacer.width
            spacers[spacer.id] = item
        }
        for (id, item) in groups where !layout.groups.contains(where: { $0.id == id }) {
            NSStatusBar.system.removeStatusItem(item)
            groups[id] = nil
        }
        for group in layout.groups {
            let item =
                groups[group.id]
                ?? {
                    let made = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                    made.autosaveName = "FurlGroup-\(group.id.uuidString)"
                    made.button?.target = self
                    made.button?.action = #selector(groupClicked(_:))
                    return made
                }()
            item.button?.identifier = NSUserInterfaceItemIdentifier(group.id.uuidString)
            item.button?.image = NSImage(systemSymbolName: group.symbol, accessibilityDescription: group.name)
            item.button?.imagePosition = .imageLeading
            let count = group.badgeCount(present: presentItems)
            item.button?.title = count > 0 ? "\(count)" : ""
            item.button?.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
            item.button?.toolTip = group.name
            groups[group.id] = item
        }
        let enabledWidgets = layout.widgets.filter(\.isEnabled)
        for (id, item) in widgets where !enabledWidgets.contains(where: { $0.id == id }) {
            NSStatusBar.system.removeStatusItem(item)
            widgets[id] = nil
        }
        for widget in enabledWidgets {
            let item =
                widgets[widget.id]
                ?? {
                    let made = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                    made.autosaveName = "FurlWidget-\(widget.id.uuidString)"
                    made.button?.target = self
                    made.button?.action = #selector(widgetClicked(_:))
                    return made
                }()
            item.button?.identifier = NSUserInterfaceItemIdentifier(widget.id.uuidString)
            item.button?.image = NSImage(systemSymbolName: widget.symbol, accessibilityDescription: widget.name)
            item.button?.imagePosition = .imageLeading
            item.button?.title = widget.badgeText
            item.button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            item.button?.toolTip = widget.name
            widgets[widget.id] = item
        }
    }

    func setFurlIconHidden(_ hidden: Bool) {
        master.isVisible = !hidden
    }

    /// Removes every Furl item, for quitting: macOS then shows all other items as they were (STYLE-08).
    func removeAll() {
        displayLink?.invalidate()
        concealer.invalidate()
        for item in [master, hiddenDivider, alwaysHiddenDivider] + Array(spacers.values) + Array(groups.values)
            + Array(widgets.values)
        {
            NSStatusBar.system.removeStatusItem(item)
        }
    }

    // MARK: Actions

    private func configureMaster() {
        guard let button = master.button else { return }
        button.target = self
        button.action = #selector(masterClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel(String(localized: "Furl", bundle: .module))
        button.toolTip = String(
            localized: "Click to show or hide items. Option-click for always-hidden items. Right-click for the menu.",
            bundle: .module)
        chevron.frame = button.bounds
        chevron.autoresizingMask = [.width, .height]
        button.addSubview(chevron)
    }

    private func configureDivider(_ item: NSStatusItem, label: String) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(dividerClicked(_:))
        button.setAccessibilityLabel(label)
        button.imagePosition = .imageOnly
    }

    @objc private func masterClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            presentMenu()
        } else if event.modifierFlags.contains(.option) {
            toggle(.alwaysHidden)
        } else {
            model?.toggleHiddenFromUser()
        }
    }

    /// A collapsed divider covers the empty stretch of the menu bar, so clicking there lands here.
    @objc private func dividerClicked(_ sender: Any?) {
        guard model?.settings.showsOnClick ?? true else { return }
        model?.toggleHiddenFromUser()
    }

    @objc private func groupClicked(_ sender: NSButton) {
        guard let id = sender.identifier.flatMap({ UUID(uuidString: $0.rawValue) }) else { return }
        model?.openSecondaryBar(group: id)
    }

    @objc private func widgetClicked(_ sender: NSButton) {
        guard let id = sender.identifier.flatMap({ UUID(uuidString: $0.rawValue) }),
            let widget = model?.layout.widgets.first(where: { $0.id == id })
        else { return }
        model?.triggerWidget(widget.action)
    }

    @objc private func screensChanged() {
        applyState(animated: false)
        Task { await model?.rescan() }
    }

    private func presentMenu() {
        guard let model, let button = master.button else { return }
        let menu = FurlMenu.make(model: model)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    // MARK: Animation

    private struct LengthAnimation {
        let item: NSStatusItem
        let from: CGFloat
        let to: CGFloat
        var start: CFTimeInterval?
    }

    private func set(_ item: NSStatusItem, to length: CGFloat, animated: Bool) {
        let key = ObjectIdentifier(item)
        let current = item.length
        guard animated, abs(current - length) > 0.5, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else {
            animations[key] = nil
            item.length = length
            return
        }
        animations[key] = LengthAnimation(item: item, from: current, to: length)
        startDisplayLink()
    }

    private func startDisplayLink() {
        guard displayLink == nil, let screen = NSScreen.screens.first else { return }
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func step(_ link: CADisplayLink) {
        for (key, var animation) in animations {
            let start = animation.start ?? link.timestamp
            animation.start = start
            let elapsed = link.timestamp - start
            if elapsed >= Self.animationLength {
                animation.item.length = animation.to
                animations[key] = nil
            } else {
                let progress = spring.progress(at: elapsed)
                animation.item.length = max(0, animation.from + (animation.to - animation.from) * progress)
                animations[key] = animation
            }
        }
        if animations.isEmpty {
            displayLink?.invalidate()
            displayLink = nil
        }
    }
}

extension ScreenGeometry {
    @MainActor
    init(_ screen: NSScreen) {
        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        self.init(
            frame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryLeft: screen.auxiliaryTopLeftArea, auxiliaryRight: screen.auxiliaryTopRightArea,
            mainDisplayHeight: mainHeight)
    }
}

/// The thin lines dividers show while their zone is open (HIDE-10).
enum DividerImage {
    static func line(dashed: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 3, height: 16), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.5).setFill()
            if dashed {
                for y in stride(from: rect.minY, to: rect.maxY, by: 4) {
                    NSRect(x: 1, y: y, width: 1, height: 2).fill()
                }
            } else {
                NSRect(x: 1, y: rect.minY, width: 1, height: rect.height).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The Furl icon: a chevron that turns half a circle on a spring when the hidden zone opens or closes.
final class ChevronView: NSView {
    private let symbol = CALayer()
    private var expanded = false
    var iconStyle: MenuBarIconStyle = .chevron {
        didSet {
            if iconStyle != oldValue {
                updateContents()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                symbol.transform =
                    iconStyle == .chevron && expanded
                    ? CATransform3DMakeRotation(.pi, 0, 0, 1) : CATransform3DIdentity
                CATransaction.commit()
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(symbol)
        symbol.contentsGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ChevronView is created in code")
    }

    /// Clicks go to the status item's button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        symbol.bounds = CGRect(x: 0, y: 0, width: 14, height: 14)
        symbol.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
        updateContents()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateContents()
    }

    func setExpanded(_ value: Bool, animated: Bool) {
        guard value != expanded else { return }
        expanded = value
        guard iconStyle == .chevron else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            symbol.transform = CATransform3DIdentity
            CATransaction.commit()
            return
        }
        let angle: CGFloat = value ? .pi : 0
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let spring = CASpringAnimation(keyPath: "transform.rotation.z")
            spring.stiffness = 250
            spring.damping = 18
            spring.mass = 0.8
            spring.fromValue = value ? 0 : CGFloat.pi
            spring.toValue = angle
            spring.duration = spring.settlingDuration
            symbol.add(spring, forKey: "turn")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        symbol.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
        CATransaction.commit()
    }

    private func updateContents() {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            .applying(.init(paletteColors: [NSColor.labelColor]))
        var contents: CGImage?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let image = NSImage(systemSymbolName: iconStyle.symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)
            var rect = CGRect(x: 0, y: 0, width: 28, height: 28)
            contents = image?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        symbol.contents = contents
        symbol.contentsScale = window?.backingScaleFactor ?? 2
    }
}
