import Foundation

/// What Settings › Appearance knows of a fill's contrast with the menu bar's items (STYLE-06, R5 of slice 11).
public enum ContrastState: Equatable, Sendable {
    /// The WCAG contrast ratio, from 1 to 21.
    case ratio(Double)
    /// The backdrop the fill shows is not known, or the fill is too translucent to judge without it: no warning.
    case unknown

    /// Whether Settings warns: a ratio below `StyleContrast.minimumRatio` (R5).
    public var warns: Bool {
        if case .ratio(let ratio) = self { return ratio < StyleContrast.minimumRatio }
        return false
    }
}

/// The contrast check of STYLE-06 and STYLE-14 (R5, R10 of slice 11): the fill's effective colour against the menu bar's
/// items, white on a dark bar and black on a light one.
public enum StyleContrast {
    /// Below this ratio Settings warns (WCAG 2's least for large text and graphics).
    public static let minimumRatio = 3.0
    /// A fill more translucent than this cannot be judged without its backdrop.
    public static let translucentAlpha = 0.3
    /// The luminance macOS's opaque materials take on a dark and on a light bar with Reduce Transparency or Increase
    /// Contrast on (R10, Q5).
    public static let opaqueDark = 0.03
    public static let opaqueLight = 0.85

    /// The contrast of `fill` with the bar's items. `backdrop` is the WCAG relative luminance of the wallpaper strip
    /// behind the bar (R11), nil when it is not known; `opaqueMaterials` is Reduce Transparency or Increase Contrast.
    public static func check(
        fill: StyleFill, foregroundIsWhite: Bool, backdrop: Double?, opaqueMaterials: Bool
    ) -> ContrastState {
        let foreground: StyleColor = foregroundIsWhite ? .white : .black
        let backdropColor = backdrop.map { StyleColor.gray(luminance: $0) }
        func effective(_ color: StyleColor) -> StyleColor? {
            if let backdropColor { return color.composited(over: backdropColor) }
            return color.alpha >= translucentAlpha
                ? StyleColor(red: color.red, green: color.green, blue: color.blue) : nil
        }
        let colors: [StyleColor?]
        switch fill {
        case .none:
            colors = [backdropColor]
        case .solid(let color):
            colors = [effective(color)]
        case .gradient(let left, let right):
            colors = [effective(left), effective(right)]
        case .material, .glass(_, .none):
            colors = [
                opaqueMaterials
                    ? StyleColor.gray(luminance: foregroundIsWhite ? opaqueDark : opaqueLight) : backdropColor
            ]
        case .glass(_, let tint?):
            // The tint is drawn over what the glass shows: the wallpaper, or the opaque grey (STYLE-06,
            // r3-c2-c3-app-display-accommodations-7).
            let shown =
                opaqueMaterials
                ? StyleColor.gray(luminance: foregroundIsWhite ? opaqueDark : opaqueLight) : backdropColor
            colors = [shown.map { tint.composited(over: $0) } ?? effective(tint)]
        }
        let known = colors.compactMap { $0 }
        guard known.count == colors.count, !known.isEmpty else { return .unknown }
        return .ratio(known.map { $0.contrast(with: foreground) }.min() ?? 21)
    }

    /// The text, white or black, that small text on `colors` takes, and the colours with the least alpha, at least
    /// `minimumAlpha`, that keeps it at `ratio` or more whatever lies behind them, from black to white
    /// (r3-c2-c3-app-display-accommodations-3, R11 of SPEC-FURL-2026-11-28-001). The text is the one that reads better
    /// on the colours themselves; a colour that reads below `ratio` even when opaque is drawn opaque.
    public static func readable(_ colors: [StyleColor], minimumAlpha: Double, ratio: Double = 4.5) -> (
        colors: [StyleColor], textIsWhite: Bool
    ) {
        func opaque(_ color: StyleColor) -> StyleColor {
            StyleColor(red: color.red, green: color.green, blue: color.blue)
        }
        let onWhite = colors.map { opaque($0).contrast(with: .white) }.min() ?? 21
        let onBlack = colors.map { opaque($0).contrast(with: .black) }.min() ?? 21
        let textIsWhite = onWhite >= onBlack
        let text: StyleColor = textIsWhite ? .white : .black
        let raised = colors.map { color -> StyleColor in
            func drawn(_ alpha: Double) -> StyleColor {
                StyleColor(red: color.red, green: color.green, blue: color.blue, alpha: alpha)
            }
            func worst(_ alpha: Double) -> Double {
                min(
                    drawn(alpha).composited(over: .black).contrast(with: text),
                    drawn(alpha).composited(over: .white).contrast(with: text))
            }
            var alpha = min(max(color.alpha, minimumAlpha), 1)
            while alpha < 1, worst(alpha) < ratio {
                alpha = min(alpha + 0.01, 1)
            }
            return drawn(alpha)
        }
        return (raised, textIsWhite)
    }
}

/// How a wallpaper is placed on its display, as far as the sampler reads it (R11 of slice 11): filling the display with
/// its proportions kept and its overflow cut, stretched to the display, or anything else, which the sampler does not read.
public enum WallpaperPlacement: Equatable, Sendable {
    case fill
    case stretch
    case other
}

/// Where the wallpaper strip behind a display's menu bar lies in its image (R11 of slice 11).
public enum WallpaperFit {
    /// The image's rectangle, in its pixels from its top left corner, that the top `barHeight` points of a display
    /// `displayWidth` by `displayHeight` points show; nil for a placement the sampler does not read or sizes that are not
    /// positive numbers.
    public static func strip(
        imageWidth: Double, imageHeight: Double, displayWidth: Double, displayHeight: Double, barHeight: Double,
        placement: WallpaperPlacement
    ) -> ScreenRect? {
        let sizes = [imageWidth, imageHeight, displayWidth, displayHeight, barHeight]
        guard sizes.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        let bar = min(barHeight, displayHeight)
        switch placement {
        case .fill:
            let scale = max(displayWidth / imageWidth, displayHeight / imageHeight)
            let cropX = (imageWidth * scale - displayWidth) / 2
            let cropY = (imageHeight * scale - displayHeight) / 2
            // Rounded outwards to whole pixels, within the image.
            let top = max(0, (cropY / scale).rounded(.down))
            let bottom = min(imageHeight, ((cropY + bar) / scale).rounded(.up))
            let left = max(0, (cropX / scale).rounded(.down))
            let right = min(imageWidth, ((cropX + displayWidth) / scale).rounded(.up))
            return ScreenRect(x: left, y: top, width: right - left, height: bottom - top)
        case .stretch:
            let bottom = min(imageHeight, (bar / displayHeight * imageHeight).rounded(.up))
            return ScreenRect(x: 0, y: 0, width: imageWidth, height: bottom)
        case .other:
            return nil
        }
    }
}

/// What the wallpaper sampler is asked (R11 of slice 11): the display, by its UUID (nil for the main one), its size in
/// points and its menu bar's height.
public struct WallpaperRequest: Equatable, Sendable {
    public var display: DisplayKey?
    public var displayWidth: Double
    public var displayHeight: Double
    public var barHeight: Double

    public init(display: DisplayKey?, displayWidth: Double, displayHeight: Double, barHeight: Double) {
        self.display = display
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.barHeight = barHeight
    }
}

/// Why the sampler gives no luminance (R11 of slice 11).
public enum WallpaperUnknown: String, Sendable {
    /// macOS gives the display no desktop picture.
    case noImage = "no-image"
    /// The picture is in a folder macOS guards with a Files and Folders prompt, so it was not opened.
    case protectedFolder = "protected-folder"
    /// The picture is not a still image: a video, a folder or something that does not decode.
    case notAStill = "not-a-still"
    case tooLarge = "too-large"
    case unreadable
    /// The picture is placed in a way the sampler does not read: fitted, centred or tiled.
    case placement
    case timedOut = "timed-out"
}

/// The sampler's answer: the strip's mean WCAG relative luminance, or why it is not known.
public enum WallpaperSample: Equatable, Sendable {
    case luminance(Double)
    case unknown(WallpaperUnknown)

    /// The luminance, nil when it is not known.
    public var luminance: Double? {
        if case .luminance(let value) = self { return value }
        return nil
    }
}

/// The accessibility display options the style reads (STYLE-14; R6, R10 of slice 11).
public struct AccessibilityOptions: Equatable, Sendable {
    public var reduceTransparency: Bool
    public var increaseContrast: Bool
    public var reduceMotion: Bool

    public init(reduceTransparency: Bool = false, increaseContrast: Bool = false, reduceMotion: Bool = false) {
        self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast
        self.reduceMotion = reduceMotion
    }

    /// Whether macOS draws materials and Liquid Glass opaque (R10).
    public var opaqueMaterials: Bool {
        reduceTransparency || increaseContrast
    }
}
