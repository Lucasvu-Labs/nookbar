import CoreGraphics
import ScreenCaptureKit

/// Computes the physical Retina backing pixel scale factor for an `SCDisplay` (`CGDisplayCopyDisplayMode` reports
/// hardware pixels vs logical points on macOS 26/27 where `SCDisplay.width` equals point width).
enum DisplayScale {
    static func scale(for display: SCDisplay?) -> Double {
        guard let display else { return 2 }
        let mode = CGDisplayCopyDisplayMode(display.displayID)
        return pixelScale(
            modePixelWidth: mode?.pixelWidth ?? 0,
            modePointWidth: mode?.width ?? 0,
            scWidth: display.width,
            frameWidth: Double(display.frame.width))
    }

    static func pixelScale(
        modePixelWidth: Int, modePointWidth: Int, scWidth: Int, frameWidth: Double
    ) -> Double {
        if modePixelWidth > 0, modePointWidth > 0 {
            return max(1, Double(modePixelWidth) / Double(modePointWidth))
        }
        if scWidth > 0, frameWidth > 0 {
            return max(1, Double(scWidth) / frameWidth)
        }
        return 2
    }
}
