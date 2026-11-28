import AppKit
import NookBarCore
import QuartzCore

/// The secondary bar's window (BAR-01, BAR-04, BAR-10, BAR-12, BAR-14, BAR-17, R1, R11): a borderless, non-activating
/// panel at the floating level that never becomes key or main and joins every Space, so that NookBar never becomes the
/// active app. It closes on a click outside it through a global and a local mouse monitor, which need no permission, and
/// on Escape while NookBar is active; NookBar watches no key globally (PERM-06), and events it posted itself, which carry
/// `SyntheticEvent.tag`, are ignored (HIDE-29).
public final class SecondaryBarPanel: NSPanel, BarPresenting {
    /// How far the bar slides down, and how long it takes to slide and fade in (BAR-12).
    public static let slide = 16.0
    public static let fadeDuration = 0.24
    /// Escape's key code.
    static let escape: UInt16 = 53

    public var onClick: ((ItemKey, ClickButton) -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onDismissRequest: ((SecondaryBarController.CloseReason) -> Void)?
    public var onPointerHoverChanged: ((Bool) -> Void)?
    public var onToggleAlwaysHidden: (() -> Void)?
    public var onSelectGroupFilter: ((UUID?) -> Void)?

    private let appIcon: (String) -> NSImage?
    private let reduceMotion: () -> Bool
    private let isTagged: (NSEvent) -> Bool
    private let content = SecondaryBarContentView()
    private var monitors: [Any] = []
    /// The frame of the item that opened the bar, in AppKit's screen points: a click there is that item's.
    private var anchorFrame: NSRect?

    /// The motion of an opening (R11.a): from `slide` above its place over `fadeDuration`, or none with Reduce Motion.
    public static func motion(reduceMotion: Bool) -> (offset: Double, duration: Double) {
        reduceMotion ? (0, 0) : (slide, fadeDuration)
    }

    public init(
        appIcon: @escaping (String) -> NSImage?, reduceMotion: @escaping () -> Bool,
        isTagged: @escaping (NSEvent) -> Bool
    ) {
        self.appIcon = appIcon
        self.reduceMotion = reduceMotion
        self.isTagged = isTagged
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        setAccessibilityLabel(String(localized: "Secondary Bar", bundle: .module))
        contentView = content
        content.onClick = { [weak self] key, button in self?.onClick?(key, button) }
        content.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        content.onHoverChanged = { [weak self] inside in self?.onPointerHoverChanged?(inside) }
        content.onToggleAlwaysHidden = { [weak self] in self?.onToggleAlwaysHidden?() }
        content.onSelectGroupFilter = { [weak self] groupID in self?.onSelectGroupFilter?(groupID) }
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// Lays `barContent` out and places the panel under `anchor`, without showing it; returns its frame.
    func layout(_ barContent: BarContent, anchor: BarAnchor) -> NSRect {
        let size = content.show(
            barContent, appIcon: appIcon,
            maximumWidth: anchor.display.frame.width - 2 * MenuBarGeometry.panelMargin)
        let frame = NSRect(
            MenuBarGeometry.secondaryBarFrame(
                width: size.width, height: size.height, anchorMaxX: anchor.frame.maxX, on: anchor.display))
        setFrame(frame, display: false)
        return frame
    }

    public private(set) var isDismissing = false
    /// Counts the transitions, so that a dismissal's completion that comes after a later one started does nothing.
    private(set) var transitionGeneration: UInt64 = 0

    static func resizeMotion(reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : 0.18
    }

    static func dismissMotion(reduceMotion: Bool) -> (offset: Double, duration: Double) {
        reduceMotion ? (0, 0) : (8.0, 0.15)
    }

    /// Shows `barContent` under `anchor` (R11.a, ADR-FURL-2026-11-26-007). The window's own alpha fades, so its shadow
    /// fades with it; a window that opens starts transparent, so no frame shows before the fade. Opening again while a
    /// dismissal fades goes on from the alpha the window has, without starting the slide over (R8 of
    /// SPEC-FURL-2026-11-28-001).
    public func present(_ barContent: BarContent, anchor: BarAnchor) {
        transitionGeneration &+= 1
        let wasShown = isVisible && !isDismissing
        let reopening = isVisible && isDismissing
        let previousFrame = frame
        isDismissing = false
        ignoresMouseEvents = false
        anchorFrame = NSRect(anchor.frame)
        let targetFrame = layout(barContent, anchor: anchor)
        if wasShown {
            let duration = Self.resizeMotion(reduceMotion: reduceMotion())
            if duration > 0, previousFrame != targetFrame {
                setFrame(previousFrame, display: false)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = duration
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1.0)
                    animator().setFrame(targetFrame, display: true)
                }
            } else {
                display()
            }
            watchClicks()
            return
        }
        let motion = Self.motion(reduceMotion: reduceMotion())
        if reopening {
            // Back from where the dismissal had got to: the alpha and the frame it has now. The mouse was ignored
            // while it faded, so its controller learns where the pointer is now (shelf hover, R8).
            onPointerHoverChanged?(targetFrame.contains(NSEvent.mouseLocation))
            setFrame(previousFrame, display: false)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = motion.duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrame(targetFrame, display: true)
                animator().alphaValue = 1
            }
        } else if motion.duration > 0 {
            alphaValue = 0
            setFrame(targetFrame.offsetBy(dx: 0, dy: motion.offset), display: false)
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = motion.duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrame(targetFrame, display: true)
                animator().alphaValue = 1
            }
        } else {
            alphaValue = 1
            orderFrontRegardless()
        }
        watchClicks()
    }

    /// Hides the bar: at once with Reduce Motion, else fading and gliding up over `dismissMotion`, ignoring the mouse
    /// meanwhile; the fade's end orders it out unless another transition started since.
    public func dismiss() {
        stopWatching()
        let motion = Self.dismissMotion(reduceMotion: reduceMotion())
        guard isVisible, motion.duration > 0 else {
            transitionGeneration &+= 1
            isDismissing = false
            ignoresMouseEvents = false
            orderOut(nil)
            alphaValue = 1
            return
        }
        guard !isDismissing else { return }
        transitionGeneration &+= 1
        let generation = transitionGeneration
        isDismissing = true
        ignoresMouseEvents = true
        let exitFrame = frame.offsetBy(dx: 0, dy: motion.offset)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = motion.duration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(exitFrame, display: false)
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            // AppKit calls this on the main queue once the fade ends.
            MainActor.assumeIsolated {
                self?.finishDismiss(generation: generation)
            }
        }
    }

    /// The end of the dismissal with `generation`: orders the bar out, unless a later transition started meanwhile.
    func finishDismiss(generation: UInt64) {
        guard transitionGeneration == generation else { return }
        isDismissing = false
        ignoresMouseEvents = false
        orderOut(nil)
        alphaValue = 1
    }

    /// A global monitor for clicks in other apps and a local one for clicks in NookBar's other windows and Escape.
    private func watchClicks() {
        guard monitors.isEmpty else { return }
        let mouse: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mouse,
            handler: { [weak self] event in
                MainActor.assumeIsolated { self?.outside(event) }
            })
        {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mouse.union(.keyDown),
            handler: { [weak self] event in
                let swallow = MainActor.assumeIsolated { self?.swallows(event) ?? false }
                return swallow ? nil : event
            })
        {
            monitors.append(local)
        }
    }

    private func stopWatching() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors = []
    }

    private func outside(_ event: NSEvent) {
        guard !isTagged(event), Self.dismisses(globalClickAt: NSEvent.mouseLocation, anchorFrame: anchorFrame) else {
            return
        }
        onDismissRequest?(.outsideClick)
    }

    /// A click in another of NookBar's windows closes the bar; a click on one of NookBar's status items is that item's
    /// to handle, so that a second click on the item that opened the bar closes it. Only Escape, which closes the bar,
    /// is swallowed.
    private func swallows(_ event: NSEvent) -> Bool {
        guard !isTagged(event) else { return false }
        if event.type == .keyDown {
            guard event.keyCode == Self.escape else { return false }
            onDismissRequest?(.escape)
            return true
        }
        if Self.dismisses(forClickIn: event.window, from: self) {
            onDismissRequest?(.outsideClick)
        }
        return false
    }

    /// Whether a click in another app at `point`, in AppKit's screen points, closes the bar (SPEC-FURL-2026-11-21-007):
    /// not one on the item that opened it. Since macOS 26 Control Center owns every status item window
    /// (ADR-FURL-2026-11-28-001), so a click on NookBar's icon reaches the global monitor as another app's, and closing
    /// there let the icon's own click open the bar again; the icon's click is its to handle, as with the local monitor.
    static func dismisses(globalClickAt point: NSPoint, anchorFrame: NSRect?) -> Bool {
        guard let anchorFrame else { return true }
        return !anchorFrame.insetBy(dx: -1, dy: -1).contains(point)
    }

    /// Whether a click in `window`, one of NookBar's own, closes `panel` (R5 of slice 10): not a click in the panel
    /// itself, nor one on one of NookBar's status items, which is that item's to handle, so that a second click on the
    /// item that opened the bar closes it, nor one in another display's secondary bar, which lives on its own.
    static func dismisses(forClickIn window: NSWindow?, from panel: NSWindow) -> Bool {
        guard window !== panel, !(window is SecondaryBarPanel) else { return false }
        if let window, window.level == .statusBar || String(describing: type(of: window)).contains("StatusBar") {
            return false
        }
        return true
    }
}

/// The bar's content (`R1`, `R2`, `R3`, `SPEC-NOOKBAR-2026-11-26-001` R4, `ADR-FURL-2026-11-26-002`): Studio Neutral
/// `Nook Shelf` Liquid Glass (`16 pt` corners, `1 pt` vertical separator before `ItemGroup` cells, sharp `1:1` Retina
/// cells with Cobalt/neutral hover & press pills, and high-contrast notices/controls).
final class SecondaryBarContentView: NSView {
    static let cornerRadius: CGFloat = 16

    var onClick: ((ItemKey, ClickButton) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onToggleAlwaysHidden: (() -> Void)?
    var onSelectGroupFilter: ((UUID?) -> Void)?

    private let glassView = NSGlassEffectView()
    private let tintLayer = CAGradientLayer()
    private var currentPictures: [ItemPicture] = []
    private var currentStyleLook: MenuBarStyle?
    private var cells: [SecondaryBarCell] = []
    private var groupSeparators: [NSView] = []
    private var labels: [NSTextField] = []
    private var settingsButtons: [NSButton] = []
    private var filterActions: [UUID?] = []
    private var hoverTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = Self.cornerRadius
        layer?.masksToBounds = true
        layer?.borderWidth = 1

        glassView.style = .regular
        glassView.cornerRadius = Self.cornerRadius
        glassView.contentView = NSView()
        glassView.autoresizingMask = [.width, .height]
        addSubview(glassView)

        tintLayer.startPoint = CGPoint(x: 0.5, y: 1)
        tintLayer.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.insertSublayer(tintLayer, above: glassView.layer)
        updateBackdropTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glassView.frame = bounds
        tintLayer.frame = bounds
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
            userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackdropTheme()
    }

    var darkBackdrop: Bool {
        let systemDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if let style = currentStyleLook, style.fill != .none {
            switch style.fill {
            case .solid(let color):
                return StyleContrast.readable([color], minimumAlpha: 0).textIsWhite
            case .gradient(let left, let right):
                return StyleContrast.readable([left, right], minimumAlpha: 0).textIsWhite
            case .glass(_, let tint?):
                return StyleContrast.readable([tint], minimumAlpha: 0).textIsWhite
            case .material(.hud):
                return true
            case .material, .glass, .none:
                break
            }
        }
        return ZoneWellTheme.isDarkBackdrop(pictures: currentPictures, darkAppearance: systemDark)
    }

    /// Whether the bar shows a style's own colour: a solid or gradient fill, or tinted glass.
    private var drawsStyleColor: Bool {
        guard let fill = currentStyleLook?.fill else { return false }
        switch fill {
        case .solid, .gradient, .glass(_, .some): return true
        case .none, .material, .glass(_, .none): return false
        }
    }

    private static func nsColor(_ color: StyleColor, minimumAlpha: Double = 0) -> NSColor {
        NSColor(
            srgbRed: CGFloat(color.red),
            green: CGFloat(color.green),
            blue: CGFloat(color.blue),
            alpha: CGFloat(max(color.alpha, minimumAlpha)))
    }

    private func updateBackdropTheme() {
        let dark = darkBackdrop
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let fillAlpha: CGFloat = reduceTransparency ? 0.98 : 0.84
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let style = currentStyleLook, style.fill != .none {
            switch style.fill {
            case .solid(let color):
                let readable = StyleContrast.readable([color], minimumAlpha: reduceTransparency ? 0.96 : 0.72)
                let tinted = Self.nsColor(readable.colors[0])
                glassView.style = .regular
                glassView.tintColor = tinted
                tintLayer.startPoint = CGPoint(x: 0.5, y: 1)
                tintLayer.endPoint = CGPoint(x: 0.5, y: 0)
                tintLayer.colors = [tinted.cgColor, tinted.cgColor]
            case .gradient(let left, let right):
                let readable = StyleContrast.readable([left, right], minimumAlpha: reduceTransparency ? 0.96 : 0.72)
                let leftColor = Self.nsColor(readable.colors[0])
                let rightColor = Self.nsColor(readable.colors[1])
                glassView.style = .regular
                glassView.tintColor = leftColor
                tintLayer.startPoint = CGPoint(x: 0, y: 0.5)
                tintLayer.endPoint = CGPoint(x: 1, y: 0.5)
                tintLayer.colors = [leftColor.cgColor, rightColor.cgColor]
            case .glass(let glassStyle, let tint):
                glassView.style = glassStyle == .clear ? .clear : .regular
                let baseTint =
                    tint.map { Self.nsColor(StyleContrast.readable([$0], minimumAlpha: 0.55).colors[0]) }
                    ?? (dark
                        ? NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.24, alpha: 0.55)
                        : NSColor.white.withAlphaComponent(0.60))
                glassView.tintColor = baseTint
                tintLayer.startPoint = CGPoint(x: 0.5, y: 1)
                tintLayer.endPoint = CGPoint(x: 0.5, y: 0)
                tintLayer.colors = [baseTint.cgColor, baseTint.cgColor]
            case .material(let material):
                glassView.style = .regular
                let matColor =
                    (material == .hud || dark)
                    ? NSColor(calibratedWhite: 0.14, alpha: fillAlpha)
                    : NSColor(calibratedWhite: 0.94, alpha: fillAlpha)
                glassView.tintColor = matColor
                tintLayer.startPoint = CGPoint(x: 0.5, y: 1)
                tintLayer.endPoint = CGPoint(x: 0.5, y: 0)
                tintLayer.colors = [matColor.cgColor, matColor.cgColor]
            case .none:
                break
            }
            if style.borderWidth > 0 {
                layer?.borderWidth = CGFloat(style.borderWidth)
                layer?.borderColor = Self.nsColor(style.borderColor).cgColor
            } else {
                layer?.borderWidth = 1
                layer?.borderColor =
                    (dark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.16)).cgColor
            }
        } else {
            glassView.style = .regular
            glassView.tintColor =
                dark
                ? NSColor(calibratedRed: 0.125, green: 0.137, blue: 0.169, alpha: 0.78)
                : NSColor(calibratedWhite: 0.98, alpha: 0.82)
            tintLayer.startPoint = CGPoint(x: 0.5, y: 1)
            tintLayer.endPoint = CGPoint(x: 0.5, y: 0)
            layer?.borderWidth = 1
            if dark {
                tintLayer.colors = [
                    NSColor(calibratedRed: 0.145, green: 0.157, blue: 0.196, alpha: fillAlpha).cgColor,
                    NSColor(calibratedRed: 0.110, green: 0.118, blue: 0.149, alpha: fillAlpha).cgColor,
                ]
                layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
            } else {
                tintLayer.colors = [
                    NSColor(calibratedWhite: 1.0, alpha: reduceTransparency ? 0.98 : 0.94).cgColor,
                    NSColor(calibratedRed: 0.933, green: 0.945, blue: 0.969, alpha: reduceTransparency ? 0.98 : 0.90)
                        .cgColor,
                ]
                layer?.borderColor = NSColor.black.withAlphaComponent(0.12).cgColor
            }
        }
        CATransaction.commit()
        let separatorColor =
            (dark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.14)).cgColor
        for separator in groupSeparators {
            separator.layer?.backgroundColor = separatorColor
        }
        // On a style's own colour, drawn at the alpha `StyleContrast.readable` chose, the texts are opaque white or
        // black, which is what that alpha keeps at 4.5:1 (R11 of SPEC-FURL-2026-11-28-001).
        let onStyleColor = drawsStyleColor
        let textColor =
            dark
            ? NSColor.white.withAlphaComponent(onStyleColor ? 1 : 0.90)
            : onStyleColor ? NSColor.black : NSColor(calibratedWhite: 0.14, alpha: 0.84)
        for label in labels {
            label.textColor = textColor
        }
        let buttonAppearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for button in settingsButtons {
            button.appearance = buttonAppearance
        }
        for cell in cells {
            cell.updateTheme(darkBackdrop: dark)
        }
    }

    /// Lays `content` out within `maximumWidth` and returns the bar's size.
    func show(_ content: BarContent, appIcon: (String) -> NSImage?, maximumWidth: Double) -> NSSize {
        for view in subviews where view !== glassView {
            view.removeFromSuperview()
        }
        cells = []
        groupSeparators = []
        labels = []
        settingsButtons = []
        filterActions = []
        currentPictures = content.cells.compactMap(\.picture)
        currentStyleLook = content.styleLook

        let padding = SecondaryBarLayout.padding
        let spacing = SecondaryBarLayout.spacing
        let rowHeight = SecondaryBarLayout.rowHeight
        let widths = content.cells.map(\.width)
        let row = SecondaryBarLayout.row(widths, maximumWidth: maximumWidth)
        let grid =
            content.cells.isEmpty
            ? (width: 0.0, height: 0.0) : SecondaryBarLayout.size(widths, maximumWidth: maximumWidth)

        // Optional header bar: group filter pills + inline Always Hidden toggle.
        var headerButtons: [NSButton] = []
        for (idx, pill) in content.groupPills.enumerated() {
            filterActions.append(pill.id)
            let displayTitle = pill.symbol != nil ? " " + pill.title : pill.title
            let button = NSButton(title: displayTitle, target: self, action: #selector(selectFilter(_:)))
            button.tag = idx
            button.bezelStyle = .recessed
            button.setButtonType(.onOff)
            button.state = pill.selected ? .on : .off
            button.showsBorderOnlyWhileMouseInside = !pill.selected
            button.controlSize = .small
            if let symbol = pill.symbol,
                let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            {
                icon.isTemplate = true
                button.image = icon
                button.imagePosition = .imageLeading
            }
            button.setAccessibilityIdentifier("secondary-bar.group.\(pill.id?.uuidString ?? "all")")
            button.sizeToFit()
            settingsButtons.append(button)
            headerButtons.append(button)
        }
        if let toggle = content.alwaysHiddenToggle {
            let title =
                toggle.isExpanded
                ? String(localized: "Hide Always Hidden", bundle: .module)
                : String(localized: "Always Hidden (+\(toggle.count))", bundle: .module)
            let button = NSButton(title: " " + title, target: self, action: #selector(toggleAlwaysHidden(_:)))
            button.bezelStyle = .recessed
            button.setButtonType(.onOff)
            button.state = toggle.isExpanded ? .on : .off
            button.showsBorderOnlyWhileMouseInside = !toggle.isExpanded
            button.controlSize = .small
            if let icon = NSImage(
                systemSymbolName: "eye.trianglebadge.exclamationmark", accessibilityDescription: nil)
            {
                icon.isTemplate = true
                button.image = icon
                button.imagePosition = .imageLeading
            }
            button.setAccessibilityIdentifier("secondary-bar.always-hidden-toggle")
            button.sizeToFit()
            settingsButtons.append(button)
            headerButtons.append(button)
        }
        let headerRowHeight = headerButtons.map { Double($0.frame.height) }.max() ?? 0
        let headerButtonsWidth =
            headerButtons.reduce(0.0) { $0 + Double($1.frame.width) }
            + spacing * Double(max(headerButtons.count - 1, 0))
        let headerTotalWidth = headerButtons.isEmpty ? 0 : min(maximumWidth, headerButtonsWidth + 2 * padding)

        // The texts under the members: "No hidden items" when there are none, then the notice and its button.
        var texts: [NSView] = []
        let textWidth = max(min(maximumWidth - 2 * padding, 320), 120)
        if content.cells.isEmpty {
            let emptyLabel = Self.label(
                String(localized: "No hidden items", bundle: .module), "secondary-bar.empty", textWidth)
            labels.append(emptyLabel)
            texts.append(emptyLabel)
        }
        if let notice = content.notice {
            let noticeLabel = Self.label(notice.text, "secondary-bar.notice", textWidth)
            labels.append(noticeLabel)
            texts.append(noticeLabel)
            if notice == .noAccessibility {
                let button = NSButton(
                    title: String(localized: "Open Settings", bundle: .module), target: self,
                    action: #selector(openSettings(_:)))
                button.setAccessibilityIdentifier("secondary-bar.open-settings")
                button.controlSize = .small
                button.sizeToFit()
                settingsButtons.append(button)
                texts.append(button)
            }
        }
        let textsHeight = texts.reduce(0) { $0 + Double($1.frame.height) } + spacing * Double(max(texts.count - 1, 0))
        let textsWidth = texts.map { Double($0.frame.width) }.max() ?? 0
        let headerExtraHeight =
            headerButtons.isEmpty
            ? 0
            : (headerRowHeight + (content.cells.isEmpty && texts.isEmpty ? 2 * padding : spacing))
        let baseGridHeight =
            content.cells.isEmpty
            ? (headerButtons.isEmpty ? 0 : padding)
            : grid.height
        let width = max(max(grid.width, headerTotalWidth), texts.isEmpty ? 0 : textsWidth + 2 * padding)
        let height =
            baseGridHeight + headerExtraHeight
            + (texts.isEmpty ? 0 : textsHeight + (content.cells.isEmpty ? 2 * padding : padding))
        frame = NSRect(x: 0, y: 0, width: width, height: height)

        let dark = darkBackdrop
        var topCursor = height - padding
        if !headerButtons.isEmpty {
            var hx = padding
            let hy = topCursor - headerRowHeight
            for button in headerButtons {
                let bw = min(Double(button.frame.width), max(24, width - hx - padding))
                button.frame = NSRect(x: hx, y: hy, width: bw, height: headerRowHeight)
                addSubview(button)
                hx += bw + spacing
                if hx >= width - padding { break }
            }
            topCursor = hy - spacing
        }
        // One row under topCursor; AppKit's y grows upwards. A row wider than the bar may be scrolls sideways, from its
        // right end, the cells nearest NookBar's icon (R5 of SPEC-FURL-2026-11-20-003).
        if !content.cells.isEmpty {
            let rowY = topCursor - rowHeight
            let scroll = row.content > row.visible ? RowScrollView(row: row, y: rowY, padding: padding) : nil
            let host = scroll?.documentView ?? self
            var x = scroll == nil ? padding : 0
            for (idx, item) in content.cells.enumerated() {
                if idx > 0, item.key.ownItem?.kind == .group {
                    let separator = NSView(
                        frame: NSRect(
                            x: x - spacing / 2 - 0.5,
                            y: (scroll == nil ? rowY : 0) + (rowHeight - 16) / 2,
                            width: 1,
                            height: 16))
                    separator.wantsLayer = true
                    separator.setAccessibilityIdentifier("secondary-bar.group-separator")
                    groupSeparators.append(separator)
                    host.addSubview(separator)
                }
                let cell = SecondaryBarCell(item, appIcon: appIcon, darkBackdrop: dark)
                cell.frame = NSRect(x: x, y: scroll == nil ? rowY : 0, width: item.width, height: rowHeight)
                cell.onClick = { [weak self] key, button in self?.onClick?(key, button) }
                cells.append(cell)
                host.addSubview(cell)
                x += item.width + spacing
            }
            if let scroll {
                addSubview(scroll)
                scroll.scrollToRightEnd()
            }
        }
        var y =
            content.cells.isEmpty
            ? topCursor
            : (topCursor - (grid.height - 2 * padding) - padding)
        for text in texts {
            y -= Double(text.frame.height)
            text.setFrameOrigin(NSPoint(x: padding, y: y))
            addSubview(text)
            y -= spacing
        }
        // While the panel's frame animates to this size, everything keeps its distance from the right edge, which
        // stays under the icon, so nothing slides sideways or clips near the icon (R8 of SPEC-FURL-2026-11-28-001).
        for view in subviews where view !== glassView {
            view.autoresizingMask = [.minXMargin]
        }
        updateBackdropTheme()
        return NSSize(width: width, height: height)
    }

    @objc private func openSettings(_ sender: Any?) {
        onOpenSettings?()
    }

    @objc private func toggleAlwaysHidden(_ sender: Any?) {
        onToggleAlwaysHidden?()
    }

    @objc private func selectFilter(_ sender: NSButton) {
        guard filterActions.indices.contains(sender.tag) else { return }
        onSelectGroupFilter?(filterActions[sender.tag])
    }

    private static func label(_ text: String, _ identifier: String, _ width: Double) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.setAccessibilityIdentifier(identifier)
        label.font = .menuFont(ofSize: 0)
        label.preferredMaxLayoutWidth = width
        let size = label.fittingSize
        label.frame = NSRect(x: 0, y: 0, width: min(Double(size.width), width), height: Double(size.height))
        return label
    }
}

/// The secondary bar's row when it is wider than the bar may be (R5 of SPEC-FURL-2026-11-20-003): it scrolls sideways
/// only, by the trackpad's swipe as AppKit gives it, and by the mouse wheel, whose turns move it `lineStep` a line.
final class RowScrollView: NSScrollView {
    /// How far one line of the mouse wheel moves the row.
    static let lineStep = 10.0

    /// A scroll view `row.visible` wide at `padding`, `y`, around a strip `row.content` wide.
    init(row: (content: Double, visible: Double), y: Double, padding: Double) {
        let height = SecondaryBarLayout.rowHeight
        super.init(frame: NSRect(x: padding, y: y, width: row.visible, height: height))
        let strip = NSView(frame: NSRect(x: 0, y: 0, width: row.content, height: height))
        documentView = strip
        hasHorizontalScroller = true
        hasVerticalScroller = false
        scrollerStyle = .overlay
        autohidesScrollers = true
        drawsBackground = false
        contentView.drawsBackground = false
        horizontalScrollElasticity = .allowed
        verticalScrollElasticity = .none
        setAccessibilityIdentifier("secondary-bar.row")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    /// The row at its right end.
    func scrollToRightEnd() {
        scrollSideways(by: -.infinity)
    }

    /// Moves the row `delta` pt towards its left end, or towards its right end when `delta` is negative.
    func scrollSideways(by delta: Double) {
        guard let strip = documentView else { return }
        let farthest = max(0, strip.frame.width - contentView.bounds.width)
        let x = min(max(contentView.bounds.origin.x - delta, 0), farthest)
        contentView.scroll(to: NSPoint(x: x, y: 0))
        reflectScrolledClipView(contentView)
    }

    /// A sideways swipe scrolls as AppKit does; a turn of a wheel with no sideways part moves the row sideways, a wheel
    /// turned up towards its left end.
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaX == 0, event.scrollingDeltaY != 0 else {
            super.scrollWheel(with: event)
            return
        }
        let delta = Double(event.scrollingDeltaY)
        scrollSideways(by: event.hasPreciseScrollingDeltas ? delta : delta * Self.lineStep)
    }
}

/// One member of the bar (R1, R2, SPEC-FURL-2026-11-17-006): a crisp Retina image (via `WellPictureImageCache`), its
/// app's template-aware icon or a menu bar symbol, hover/press pill affordance, and full `"App – Item"` tooltips.
final class SecondaryBarCell: NSButton {
    var key: ItemKey?
    var onClick: ((ItemKey, ClickButton) -> Void)?
    private var cellPicture: ItemPicture?
    private var darkBackdrop = true
    private var isHovered = false
    private var isPressed = false
    private var hoverTrackingArea: NSTrackingArea?

    convenience init(_ cell: BarContent.Cell, appIcon: (String) -> NSImage?, darkBackdrop: Bool = true) {
        self.init(frame: .zero)
        key = cell.key
        cellPicture = cell.picture
        self.darkBackdrop = darkBackdrop
        let badge = cell.badgeText ?? ""
        title = badge
        font = .systemFont(ofSize: 11, weight: .semibold)
        isBordered = false
        imagePosition = badge.isEmpty ? .imageOnly : .imageLeading
        imageScaling = .scaleProportionallyDown
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = 6
        image = Self.image(for: cell, appIcon: appIcon)
        toolTip = cell.tooltipText
        setAccessibilityLabel(cell.tooltipText)
        target = self
        action = #selector(clicked(_:))
        updateTheme(darkBackdrop: darkBackdrop)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
            userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        isPressed = false
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        updateAppearance()
        super.mouseDown(with: event)
        isPressed = false
        updateAppearance()
    }

    static func contrastingBackingColor(for picture: ItemPicture?, darkAppearance: Bool) -> NSColor? {
        guard let picture, picture.needsContrastingBacking(darkAppearance: darkAppearance) else { return nil }
        return darkAppearance
            ? NSColor.white.withAlphaComponent(0.86)
            : NSColor(calibratedRed: 0.125, green: 0.137, blue: 0.165, alpha: 0.88)
    }

    func updateTheme(darkBackdrop: Bool) {
        self.darkBackdrop = darkBackdrop
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        if let backing = Self.contrastingBackingColor(for: cellPicture, darkAppearance: darkBackdrop) {
            layer?.backgroundColor = backing.cgColor
        } else if isPressed {
            layer?.backgroundColor =
                darkBackdrop
                ? NSColor.white.withAlphaComponent(0.24).cgColor
                : NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        } else if isHovered {
            layer?.backgroundColor =
                darkBackdrop
                ? NSColor.white.withAlphaComponent(0.15).cgColor
                : NSColor.controlAccentColor.withAlphaComponent(0.11).cgColor
        } else {
            layer?.backgroundColor = nil
        }
        if cellPicture == nil {
            let tint =
                darkBackdrop
                ? NSColor.white.withAlphaComponent(0.92)
                : NSColor(calibratedWhite: 0.12, alpha: 0.85)
            contentTintColor = tint
        } else {
            contentTintColor = nil
        }
    }

    /// The item's cached picture sized at exact `1:1` Retina `pointScale` (never mutating cached `NSImage` size), else
    /// its app icon or a menu bar symbol, never another app's picture for an item NookBar cannot name (BAR-02).
    static func image(for cell: BarContent.Cell, appIcon: (String) -> NSImage?, fitting: NSSize? = nil) -> NSImage? {
        if let picture = cell.picture,
            let cached = WellPictureImageCache.shared.image(for: picture.png),
            let image = cached.copy() as? NSImage,
            picture.pixelWidth > 0, picture.pixelHeight > 0
        {
            let naturalWidth: Double
            let naturalHeight: Double
            if let pointScale = picture.pointScale, pointScale > 0 {
                naturalWidth = Double(picture.pixelWidth) / pointScale
                naturalHeight = Double(picture.pixelHeight) / pointScale
            } else {
                let targetWidth = (picture.pointWidth ?? cell.width)
                let fallbackScale = targetWidth > 0 ? Double(picture.pixelWidth) / targetWidth : 2.0
                let safeScale = fallbackScale > 0 ? fallbackScale : 2.0
                naturalWidth = Double(picture.pixelWidth) / safeScale
                naturalHeight = Double(picture.pixelHeight) / safeScale
            }
            let maxWidth = fitting.map { max(Double($0.width), 1) } ?? max(cell.width, naturalWidth)
            let maxHeight = fitting.map { max(Double($0.height), 1) } ?? SecondaryBarLayout.rowHeight
            if naturalWidth <= maxWidth, naturalHeight <= maxHeight {
                image.size = NSSize(width: naturalWidth, height: naturalHeight)
            } else {
                let factor = min(maxWidth / max(naturalWidth, 1), maxHeight / max(naturalHeight, 1))
                image.size = NSSize(width: naturalWidth * factor, height: naturalHeight * factor)
            }
            return image
        }
        let maxSide = fitting.map { Double(min($0.width, $0.height)) } ?? 18
        if let sfSymbol = cell.sfSymbol,
            let symbolImage = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: cell.tooltipText)
        {
            symbolImage.isTemplate = true
            return symbolImage
        }
        if let icon = appIcon(cell.key.bundleIdentifier)?.copy() as? NSImage {
            icon.size = NSSize(width: maxSide, height: maxSide)
            return icon
        }
        let symbol = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: cell.tooltipText)
        symbol?.isTemplate = true
        return symbol
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func rightMouseDown(with event: NSEvent) {
        if let key {
            onClick?(key, .right)
        }
    }

    @objc private func clicked(_ sender: Any?) {
        if let key {
            onClick?(key, .left)
        }
    }
}

extension ClickReason {
    /// The notice the bar shows (R3), and the words AppleScript and Shortcuts get (R2 of slice 12).
    public var text: String {
        switch self {
        case .noAccessibility:
            String(localized: "NookBar needs Accessibility to click hidden items.", bundle: .module)
        case .cannotPost:
            String(localized: "macOS does not let NookBar click items right now.", bundle: .module)
        case .recording:
            String(localized: "This copy of NookBar records its clicks and posts none.", bundle: .module)
        case .zonesProblem:
            String(localized: "NookBar's items are out of order, so it cannot click hidden items.", bundle: .module)
        case .arranging:
            String(localized: "NookBar is moving items. Click again in a moment.", bundle: .module)
        case .blocked:
            String(
                localized:
                    "NookBar did not click: Zoom, Mission Control, Spotlight or a change of Space was in the way.",
                bundle: .module)
        case .noRoom:
            String(localized: "The menu bar had no room to show that item.", bundle: .module)
        case .notShown(otherDisplay: true, notch: true):
            String(
                localized:
                    "There is no room for that item right of the notch. Click it in the other display's menu bar, or keep fewer items in Visible in Settings › Menu Bar.",
                bundle: .module)
        case .notShown(otherDisplay: false, notch: true):
            String(
                localized:
                    "There is no room for that item right of the notch. Keep fewer items in Visible in Settings › Menu Bar.",
                bundle: .module)
        case .notShown(otherDisplay: true, notch: false):
            String(
                localized:
                    "This display's menu bar has no room for that item. Click it from the other display's menu bar, or move it to Visible in Settings › Menu Bar.",
                bundle: .module)
        case .notShown(otherDisplay: false, notch: false):
            String(
                localized:
                    "The menu bar has no room to show that item. Move it to Visible in Settings › Menu Bar.",
                bundle: .module)
        case .mouseInUse:
            String(localized: "NookBar did not click: the mouse was in use.", bundle: .module)
        case .interrupted:
            String(localized: "The click was interrupted.", bundle: .module)
        }
    }
}
