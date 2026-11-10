import AppKit
import NookBarCore
import QuartzCore

/// What one display's overlay paints (R3 of slice 11): the style, the bar's height at the overlay's top, with the
/// shadow's extent below it when the shadow is on, and whether the bar's items are white, which a material and Liquid
/// Glass take as their look (Q4).
public struct OverlayLook: Equatable, Sendable {
    public var style: MenuBarStyle
    public var barHeight: Double
    public var darkBar: Bool
    /// STYLE-09's pills, measured from the overlay's top-left corner: nil paints one bar, an empty list nothing (R4 of
    /// slice 14).
    public var pills: [ScreenRect]?

    public init(style: MenuBarStyle, barHeight: Double, darkBar: Bool, pills: [ScreenRect]? = nil) {
        self.style = style
        self.barHeight = barHeight
        self.darkBar = darkBar
        self.pills = pills
    }
}

/// One display's overlay as `StyleController` drives it: `StyleOverlayPanel` in the app, a recorder in tests.
@MainActor
public protocol StyleOverlayHosting: AnyObject {
    /// The number the window list gives the overlay's window (R2).
    var windowNumber: Int { get }
    var overlayFrame: ScreenRect { get }
    var isShown: Bool { get }
    /// Whether a change of look is fading in, and with it a display link runs (R6).
    var isTransitioning: Bool { get }
    func place(_ frame: ScreenRect)
    /// Draws `look`: fading it in over the drawn one when `animated`, else at once. The look already drawn changes
    /// nothing.
    func apply(_ look: OverlayLook, animated: Bool)
    /// Orders the overlay in, transparent, or out, without drawing anything again (Idempotency); `reveal()` makes it
    /// paint once a check found it behind its menu bar (R2, INV3).
    func show()
    func reveal()
    func hide()
    func close()
}

/// A display's style overlay (STYLE-01, R1 of slice 11): a borderless, non-activating panel at the menu bar's level,
/// read at run time, that never takes a click, a key or the main window, joins every Space and stays put in Mission
/// Control, with no full-screen role, so a full-screen app's Space never shows it. It is transparent but for the look it
/// draws with Core Animation's layers and AppKit's effect views, so it never draws again while the look stays (R6).
public final class StyleOverlayPanel: NSPanel, StyleOverlayHosting {
    /// How long a change of look fades in (Q8).
    public static let fadeDuration = 0.25
    /// The step a fade writes at once, as its first frame: one frame at 60 Hz (as `LengthAnimation` does).
    static let firstStep = 1.0 / 60

    private let makeTicker: () -> any FrameTicker
    private let container = NSView()
    /// The look on screen, and the one fading in over it.
    private(set) var drawn: StyleLookView?
    private(set) var incoming: StyleLookView?
    private var ticker: (any FrameTicker)?
    private var fadeStart: Double?
    private var fadeDuration = StyleOverlayPanel.fadeDuration
    private var fadeEnded: (() -> Void)?

    /// `makeTicker` gives the display link a fade steps on: the overlay's own display's in the app.
    public init(level: Int, makeTicker: @escaping () -> any FrameTicker) {
        self.makeTicker = makeTicker
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        setAccessibilityElement(false)
        container.wantsLayer = true
        contentView = container
        // Set last: NSPanel's floating flag, among others, resets a window's level.
        self.level = NSWindow.Level(rawValue: level)
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public var overlayFrame: ScreenRect { ScreenRect(frame) }
    public var isShown: Bool { isVisible }
    public var isTransitioning: Bool { incoming != nil }

    public func place(_ frame: ScreenRect) {
        setFrame(NSRect(frame), display: false)
        container.frame = NSRect(origin: .zero, size: self.frame.size)
        for view in [drawn, incoming].compactMap({ $0 }) {
            view.frame = container.bounds
            view.place()
        }
    }

    public func apply(_ look: OverlayLook, animated: Bool) {
        let name: NSAppearance.Name = look.darkBar ? .darkAqua : .aqua
        if appearance?.name != name {
            appearance = NSAppearance(named: name)
        }
        if let incoming {
            guard incoming.look != look else { return }
            // A change during a fade ends that fade at its look, and fades on from there.
            endFade()
        } else if drawn?.look == look {
            return
        }
        let view = add(look)
        guard animated, drawn != nil else {
            replaceDrawn(with: view)
            return
        }
        incoming = view
        startFade(duration: Self.fadeDuration, ticker: makeTicker(), ended: nil)
    }

    /// Ordered in transparent: the Window Server lists a window some 50 ms after it is ordered in, so the overlay paints
    /// nothing until a check finds it behind its menu bar (R2, INV3; measured on 2026-11-10).
    public func show() {
        alphaValue = 0
        orderFrontRegardless()
    }

    public func reveal() {
        alphaValue = 1
    }

    public func hide() {
        orderOut(nil)
        alphaValue = 0
    }

    public override func close() {
        stopFade()
        orderOut(nil)
        super.close()
    }

    /// `make measure`'s fade (R6.b): from the drawn look to the same look with its fill a little more opaque, over
    /// `duration`, on `ticker`, returning once it ends. Nothing is saved.
    public func benchTransition(duration: Double, ticker: any FrameTicker) async {
        if incoming != nil { endFade() }
        guard let drawn else { return }
        var look = drawn.look
        look.style.borderColor = StyleColor(
            red: look.style.borderColor.red, green: look.style.borderColor.green, blue: look.style.borderColor.blue,
            alpha: look.style.borderColor.alpha > 0.5 ? 0.25 : 0.75)
        incoming = add(look)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            startFade(duration: duration, ticker: ticker) { continuation.resume() }
        }
    }

    /// A view of `look` over the container, laid out for it.
    private func add(_ look: OverlayLook) -> StyleLookView {
        let view = StyleLookView(look: look, frame: container.bounds)
        container.addSubview(view)
        view.place()
        return view
    }

    private func replaceDrawn(with view: StyleLookView) {
        drawn?.removeFromSuperview()
        view.alphaValue = 1
        drawn = view
        incoming = nil
    }

    /// Fades `incoming` in over `duration`: the first step at once, then one per frame of `ticker` (Q8).
    private func startFade(duration: Double, ticker: any FrameTicker, ended: (() -> Void)?) {
        fadeDuration = max(duration, Self.firstStep)
        fadeStart = nil
        fadeEnded = ended
        self.ticker = ticker
        incoming?.alphaValue = Self.firstStep / fadeDuration
        ticker.start { [weak self] time in
            self?.frame(at: time)
        }
    }

    /// The first frame stands for the step written at once; each later one sets the incoming look's opacity, and the
    /// frame at or after the fade's duration ends it.
    private func frame(at time: Double) {
        guard let start = fadeStart else {
            fadeStart = time - Self.firstStep
            return
        }
        let progress = (time - start) / fadeDuration
        guard progress < 1 else {
            endFade()
            return
        }
        incoming?.alphaValue = progress
    }

    /// Ends the fade at its look.
    private func endFade() {
        ticker?.stop()
        ticker = nil
        if let incoming {
            replaceDrawn(with: incoming)
        }
        let ended = fadeEnded
        fadeEnded = nil
        ended?()
    }

    /// Stops a fade where it is, as the overlay closes.
    private func stopFade() {
        ticker?.stop()
        ticker = nil
        incoming?.removeFromSuperview()
        incoming = nil
        let ended = fadeEnded
        fadeEnded = nil
        ended?()
    }
}

/// One look as layers and views (R3, R12 of slice 11): the bar at the top, with its fill, its radius and its border
/// drawn inside it; the shadow, when on, in a layer masked to the part below the bar.
final class StyleLookView: NSView {
    let look: OverlayLook
    let barView = NSView()
    /// The shadow's host over the whole view, masked to the part below the bar.
    let shadowHost = CALayer()
    private(set) var shadowLayer: CALayer?
    private(set) var fillLayer: CALayer?
    private(set) var gradientLayer: CAGradientLayer?
    private(set) var effectView: NSVisualEffectView?
    private(set) var glassView: NSGlassEffectView?
    private let shadowMask = CALayer()
    /// With pills, the bar shows only inside them, and their border is drawn as one path (R4 of slice 14).
    private(set) var pillMask: CAShapeLayer?
    private(set) var pillBorder: CAShapeLayer?

    var barLayer: CALayer {
        barView.layer ?? CALayer()
    }

    init(look: OverlayLook, frame: NSRect) {
        self.look = look
        super.init(frame: frame)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        barView.wantsLayer = true
        addSubview(barView)
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        place()
    }

    /// Lays the bar, the fill and the shadow out for the view's bounds, with no animation.
    func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let height = min(look.barHeight, bounds.height)
        let bar = NSRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
        barView.frame = bar
        fillLayer?.frame = barView.bounds
        gradientLayer?.frame = barView.bounds
        effectView?.frame = barView.bounds
        glassView?.frame = barView.bounds
        shadowHost.frame = bounds
        shadowMask.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height - height, 0))
        let pillsPath = look.pills.map { pillPath($0, in: bar.size) }
        pillMask?.frame = barView.bounds
        pillMask?.path = pillsPath
        pillBorder?.frame = barView.bounds
        pillBorder?.path = pillsPath
        if let shadowLayer {
            shadowLayer.frame = bar
            let radius = look.style.cornerRadius(forBarHeight: height)
            shadowLayer.shadowPath =
                pillsPath
                ?? CGPath(
                    roundedRect: CGRect(origin: .zero, size: bar.size), cornerWidth: radius, cornerHeight: radius,
                    transform: nil)
        }
    }

    /// The pills as one path in the bar's own coordinates, whose origin is its bottom-left corner.
    private func pillPath(_ pills: [ScreenRect], in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        for pill in pills {
            let rect = CGRect(x: pill.x, y: size.height - pill.y - pill.height, width: pill.width, height: pill.height)
            let radius = min(look.style.cornerRadius, rect.height / 2, rect.width / 2)
            path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
        }
        return path
    }

    private func build() {
        let style = look.style
        let radius = style.cornerRadius(forBarHeight: look.barHeight)
        let layer = barLayer
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        if look.pills != nil {
            // Pills (STYLE-09): the fill shows only inside them, and the mask clips the outer half of the border's
            // stroke, so a stroke twice as wide draws the border inside each pill.
            let mask = CAShapeLayer()
            layer.mask = mask
            pillMask = mask
        } else {
            layer.cornerRadius = radius
            // A border draws inside the layer's bounds, above its sublayers (STYLE-03).
            layer.borderWidth = style.borderWidth
            layer.borderColor = style.borderWidth > 0 ? style.borderColor.cgColor : nil
        }
        switch style.fill {
        case .none:
            break
        case .solid(let color):
            let fill = CALayer()
            fill.backgroundColor = color.cgColor
            layer.insertSublayer(fill, at: 0)
            fillLayer = fill
        case .gradient(let left, let right):
            let gradient = CAGradientLayer()
            gradient.colors = [left.cgColor, right.cgColor]
            gradient.startPoint = CGPoint(x: 0, y: 0.5)
            gradient.endPoint = CGPoint(x: 1, y: 0.5)
            layer.insertSublayer(gradient, at: 0)
            gradientLayer = gradient
        case .material(let material):
            let effect = NSVisualEffectView()
            effect.material = material.effectMaterial
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.autoresizingMask = [.width, .height]
            barView.addSubview(effect)
            effectView = effect
        case .glass(let glass, let tint):
            let view = NSGlassEffectView()
            view.style = glass == .clear ? .clear : .regular
            view.tintColor = tint.map(\.nsColor)
            view.cornerRadius = radius
            view.contentView = NSView()
            view.autoresizingMask = [.width, .height]
            barView.addSubview(view)
            glassView = view
        }
        // The pills' border goes on top of the fill, the material or the glass.
        if look.pills != nil, style.borderWidth > 0 {
            let border = CAShapeLayer()
            border.fillColor = nil
            border.strokeColor = style.borderColor.cgColor
            border.lineWidth = style.borderWidth * 2
            layer.addSublayer(border)
            pillBorder = border
        }
        if style.shadow {
            let shadow = CALayer()
            shadow.shadowColor = CGColor(gray: 0, alpha: 1)
            shadow.shadowOpacity = Float(StyleShadow.opacity)
            shadow.shadowRadius = StyleShadow.blur
            shadow.shadowOffset = CGSize(width: 0, height: -StyleShadow.offset)
            shadowHost.addSublayer(shadow)
            shadowMask.backgroundColor = CGColor(gray: 0, alpha: 1)
            shadowHost.mask = shadowMask
            self.layer?.insertSublayer(shadowHost, at: 0)
            shadowLayer = shadow
        }
    }
}

extension StyleMaterial {
    /// The system material each of NookBar's four names (Q4 of slice 11).
    var effectMaterial: NSVisualEffectView.Material {
        switch self {
        case .menu: .menu
        case .sidebar: .sidebar
        case .hud: .hudWindow
        case .underWindow: .underWindowBackground
        }
    }
}

extension StyleColor {
    /// The colour in sRGB.
    var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}
