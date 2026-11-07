#if DEBUG
    import AppKit
    import ScreenCaptureKit

    /// `make snapshots` (Debug builds only): a window of this process as the window server draws it, Liquid Glass and
    /// vibrancy included, which `cacheDisplay` leaves out (R12 of the slice 2 spec). ScreenCaptureKit's content of the
    /// current process lists only this process's windows and needs no Screen Recording permission, so it shows no
    /// prompt (macOS 14.4 and later).
    enum SnapshotCapture {
        /// The PNG of `window`, or nil when ScreenCaptureKit does not list or capture it.
        static func png(of window: NSWindow) async -> Data? {
            await png(windowNumber: window.windowNumber)
        }

        /// ScreenCaptureKit's objects stay inside this function; only the PNG's bytes leave it.
        private nonisolated static func png(windowNumber: Int) async -> Data? {
            guard let content = try? await SCShareableContent.currentProcess,
                let window = content.windows.first(where: { $0.windowID == CGWindowID(windowNumber) })
            else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            configuration.width = Int((filter.contentRect.width * scale).rounded())
            configuration.height = Int((filter.contentRect.height * scale).rounded())
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            // A sheet is a child window, which the window server draws only with its parent.
            configuration.includeChildWindows = true
            guard
                let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: configuration)
            else { return nil }
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }
    }
#endif
