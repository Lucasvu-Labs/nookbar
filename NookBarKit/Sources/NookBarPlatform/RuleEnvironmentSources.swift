import AppKit
import Foundation
import NookBarCore

/// Connected displays watched through AppKit's screen-parameter notification (`SPEC-FURL-2026-11-18-003` R1).
@MainActor
public final class ConnectedDisplays: DisplayWatching {
    private var observer: (any NSObjectProtocol)?

    public init() {}

    public func start(_ handler: @escaping @MainActor (Set<DisplayKey>) -> Void) -> Set<DisplayKey> {
        stop()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                handler(Self.currentKeys())
            }
        }
        return Self.currentKeys()
    }

    public func stop() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = nil
    }

    public static func currentKeys() -> Set<DisplayKey> {
        Set(NSScreen.screens.compactMap(DisplayKeys.key(of:)))
    }

    public static func choices() -> [(key: DisplayKey, name: String)] {
        NSScreen.screens.compactMap { screen in
            DisplayKeys.key(of: screen).map { ($0, screen.localizedName) }
        }
    }
}

/// System dark/light appearance watched through `NSApplication.effectiveAppearance` KVO (`SPEC-FURL-2026-11-18-003` R1).
@MainActor
public final class SystemAppearanceObserver: AppearanceWatching {
    private var observation: NSKeyValueObservation?
    private var lastDark: Bool?

    public init() {}

    public func start(_ handler: @escaping @MainActor (Bool) -> Void) -> Bool {
        stop()
        let initial = Self.isDark(NSApplication.shared.effectiveAppearance)
        lastDark = initial
        observation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            // KVO may call on any thread; read the appearance on the main actor, which owns it.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let dark = Self.isDark(NSApplication.shared.effectiveAppearance)
                    guard self.lastDark != dark else { return }
                    self.lastDark = dark
                    handler(dark)
                }
            }
        }
        return initial
    }

    public func stop() {
        observation?.invalidate()
        observation = nil
        lastDark = nil
    }

    public static func isDark(_ appearance: NSAppearance?) -> Bool {
        appearance?.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
