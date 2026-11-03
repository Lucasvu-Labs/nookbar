import AppKit
import NookBarCore
import SwiftUI

/// Paints the menu bar style on each display (STYLE-01 to STYLE-05). The window sits at the menu bar's own level,
/// under the items, and ignores the mouse, so menu titles and items stay on top and clickable; with the style off
/// there is no window at all and the menu bar looks as Apple made it (STYLE-08).
@MainActor
final class StyleOverlayController {
    private weak var model: FurlModel?
    private var windows: [String: NSWindow] = [:]

    init(model: FurlModel) {
        self.model = model
        update()
    }

    func update() {
        guard let model else { return }
        var seen = Set<String>()
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        for screen in NSScreen.screens {
            let key = screen.displayKey
            let style = model.settings.style.style(forDisplay: key)
            guard style.isActive else { continue }
            seen.insert(key)
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - bar, width: screen.frame.width, height: bar)
            let window = windows[key] ?? Self.makeWindow()
            windows[key] = window
            window.setFrame(frame, display: false)
            // Pills sit behind items on this display, in the window's own coordinates.
            let barTop = Geometry.quartzRect(fromCocoa: frame, mainDisplayHeight: mainHeight)
            let pills =
                style.separatePills
                ? model.items.map { $0.frame }.filter { barTop.intersects($0) }.map {
                    CGRect(x: $0.minX - barTop.minX, y: 0, width: $0.width, height: bar)
                } : []
            window.contentView = NSHostingView(rootView: MenuBarStyleView(style: style, pills: pills))
            window.orderFrontRegardless()
        }
        for (key, window) in windows where !seen.contains(key) {
            window.orderOut(nil)
            windows[key] = nil
        }
    }

    func removeAll() {
        windows.values.forEach { $0.orderOut(nil) }
        windows = [:]
    }

    private static func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        // statusWindow − 1, the menu bar's own level (STYLE-01): macOS still draws the menu titles and the items on
        // top. Any lower and the menu bar of macOS 26 hides the style altogether.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        return window
    }
}

extension NSScreen {
    /// A display's ID as text, for per-display styles.
    var displayKey: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number.map { "\($0.uint32Value)" } ?? localizedName
    }
}

struct MenuBarStyleView: View {
    let style: MenuBarStyle
    let pills: [CGRect]

    var body: some View {
        GeometryReader { proxy in
            if style.separatePills {
                ForEach(Array(pills.enumerated()), id: \.offset) { _, frame in
                    shape
                        .fill(fill)
                        .overlay(shape.strokeBorder(Color(style.borderColor), lineWidth: style.borderWidth))
                        .shadow(color: .black.opacity(style.shadow ? 0.35 : 0), radius: 4, y: 2)
                        .frame(width: frame.width + 4, height: max(0, proxy.size.height - 4))
                        .position(x: frame.midX, y: proxy.size.height / 2)
                }
            } else {
                shape
                    .fill(fill)
                    .overlay(shape.strokeBorder(Color(style.borderColor), lineWidth: style.borderWidth))
                    .shadow(color: .black.opacity(style.shadow ? 0.35 : 0), radius: 4, y: 2)
                    .padding(.bottom, style.shadow ? 3 : 0)
            }
        }
        .background(vibrancy)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
    }

    private var fill: AnyShapeStyle {
        switch style.fill {
        case .none, .vibrancy: AnyShapeStyle(Color.clear)
        case .solid(let color): AnyShapeStyle(Color(color))
        case .gradient(let first, let second):
            AnyShapeStyle(
                LinearGradient(colors: [Color(first), Color(second)], startPoint: .leading, endPoint: .trailing))
        }
    }

    @ViewBuilder private var vibrancy: some View {
        if style.fill == .vibrancy {
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}

extension Color {
    init(_ color: RGBAColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension RGBAColor {
    init(_ color: Color) {
        let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(
            red: resolved.redComponent, green: resolved.greenComponent, blue: resolved.blueComponent,
            alpha: resolved.alphaComponent)
    }
}

// MARK: - Recording shortcuts

/// A field that records the next key combination pressed while it listens (SEARCH-05). Escape cancels; Delete
/// clears the shortcut.
struct HotKeyRecorder: View {
    @Binding var hotKey: HotKey?
    @State private var listening = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            listening ? stop() : start()
        } label: {
            Group {
                if listening {
                    Text("Press a shortcut…", bundle: .module)
                } else if let hotKey {
                    Text(verbatim: hotKey.displayText).monospaced()
                } else {
                    Text("Record Shortcut", bundle: .module)
                }
            }
            .frame(minWidth: 130)
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        listening = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53:
                stop()
            case 51, 117:
                hotKey = nil
                stop()
            default:
                let recorded = HotKey(
                    keyCode: UInt32(event.keyCode), modifiers: KeyModifiers(event.modifierFlags),
                    keyLabel: Self.label(for: event))
                if recorded.isUsable {
                    hotKey = recorded
                    stop()
                } else {
                    NSSound.beep()
                }
            }
            return nil
        }
    }

    private func stop() {
        listening = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    static func label(for event: NSEvent) -> String {
        switch event.keyCode {
        case 49: "Space"
        case 36: "↩"
        case 48: "⇥"
        case 123: "←"
        case 124: "→"
        case 125: "↓"
        case 126: "↑"
        case 122: "F1"
        case 120: "F2"
        case 99: "F3"
        case 118: "F4"
        case 96: "F5"
        case 97: "F6"
        case 98: "F7"
        case 100: "F8"
        case 101: "F9"
        case 109: "F10"
        case 103: "F11"
        case 111: "F12"
        default: (event.charactersIgnoringModifiers ?? "?").uppercased()
        }
    }
}

extension KeyModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var modifiers: KeyModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        self = modifiers
    }
}
