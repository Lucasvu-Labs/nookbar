import AppKit
import NookBarCore
import Testing

@testable import NookBarUI

/// The permission helper's window (R3, R6 and D3 of SPEC-FURL-2026-11-16-001): a non-activating utility panel that
/// cannot be moved, with NookBar's icon to drag, what to do, and Restart NookBar for Screen Recording.
@MainActor
@Suite("Permission helper panel")
struct PermissionHelperPanelTests {
    static let bundle = URL(fileURLWithPath: "/Applications/NookBar.app")

    @Test("a non-activating utility panel with a close button, floating on every Space, that cannot be moved (D3)")
    func panel() {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.utilityWindow))
        #expect(panel.styleMask.contains(.titled))
        #expect(panel.styleMask.contains(.closable))
        #expect(panel.standardWindowButton(.closeButton) != nil)
        #expect(panel.level == .floating)
        #expect(!panel.isMovable)
        #expect(!panel.isMovableByWindowBackground)
        #expect(!panel.canBecomeMain)
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    @Test("a drag carries the running copy's bundle as a file URL, offered to copy outside NookBar (R3.b, INV4)")
    func dragItem() throws {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        let url = try #require(panel.iconView.draggingItem().item as? NSURL)
        #expect(url as URL == Self.bundle)
        #expect(AppIconDragView.operations(for: .outsideApplication).contains(.copy))
        #expect(AppIconDragView.operations(for: .withinApplication).isEmpty)
        #expect(!panel.iconView.mouseDownCanMoveWindow)
    }

    @Test("Accessibility's helper names it and says what to do, with no Restart NookBar (R3.a, R6.b)")
    func accessibility() {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        panel.setContent(PermissionHelperContent(permission: .accessibility, offersRestart: false))
        let text = Snapshots.describe(panel)
        #expect(text.contains("text: Accessibility"))
        #expect(text.contains("text: Drag NookBar into the list, then turn it on."))
        #expect(
            text.contains(
                "text: Already in the list but still not allowed? Turn it off and on again, or remove it with − and drag it in again."
            ))
        #expect(!text.contains("Restart NookBar"))
        // R1.c of SPEC-FURL-2026-11-18-007: the usual helper has no note on a removed row.
        #expect(!text.contains("Removed NookBar"))
    }

    @Test("Screen Recording's helper says a restart applies it and offers Restart NookBar, which it reports (R6.a)")
    func screenRecording() throws {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        var restarts = 0
        panel.onRestart = { restarts += 1 }
        panel.setContent(PermissionHelperContent(permission: .screenRecording, offersRestart: true))
        let text = Snapshots.describe(panel)
        #expect(text.contains("text: Screen Recording"))
        #expect(text.contains("text: macOS applies Screen Recording after NookBar restarts."))
        #expect(text.contains("button: Restart NookBar"))
        #expect(!text.contains("Removed NookBar"))
        panel.restartButton.performClick(nil)
        #expect(restarts == 1)
    }

    @Test(
        "read as allowed, it says macOS does not tell NookBar of a removed row, offers Restart NookBar and hides the other notes (R1 of SPEC-FURL-2026-11-18-007)"
    )
    func readAsAllowed() {
        for permission in [Permission.accessibility, .screenRecording] {
            let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
            var restarts = 0
            panel.onRestart = { restarts += 1 }
            panel.setContent(PermissionHelperContent(permission: permission, offersRestart: true, readsAllowed: true))
            let text = Snapshots.describe(panel)
            #expect(text.contains("text: \(permission.title)"))
            #expect(text.contains("text: Drag NookBar into the list, then turn it on."))
            #expect(
                text.contains(
                    "text: Removed NookBar from this list while it was running? macOS doesn't tell NookBar, so it still shows Allowed. Drag NookBar in again and turn it on, or restart NookBar to read the list again."
                ), "\(permission)")
            #expect(!text.contains("Already in the list"), "\(permission)")
            #expect(!text.contains("macOS applies Screen Recording"), "\(permission)")
            #expect(text.contains("button: Restart NookBar"), "\(permission)")
            panel.restartButton.performClick(nil)
            #expect(restarts == 1)
        }
    }

    @Test("the close button reports the close and leaves the hiding to the controller (R4)")
    func close() {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        var closes = 0
        panel.onClose = { closes += 1 }
        #expect(panel.delegate === panel)
        #expect(!panel.windowShouldClose(panel))
        #expect(closes == 1)
    }

    @Test(
        "every line and Restart NookBar sit whole inside the panel, 16 pt above its bottom edge (owner's check 2026-11-16)",
        .tags(.negative))
    func nothingClipped() throws {
        for content in [
            PermissionHelperContent(permission: .screenRecording, offersRestart: true),
            PermissionHelperContent(permission: .accessibility, offersRestart: false),
            PermissionHelperContent(permission: .accessibility, offersRestart: true, readsAllowed: true),
            PermissionHelperContent(permission: .screenRecording, offersRestart: true, readsAllowed: true),
        ] {
            let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
            panel.setContent(content)
            let size = panel.size
            let visible = NSScreen.main?.visibleFrame ?? .zero
            panel.show(
                at: ScreenRect(
                    x: Double(visible.minX) + 40, y: Double(visible.minY) + 40, width: size.width, height: size.height))
            defer { panel.hide() }
            panel.contentView?.layoutSubtreeIfNeeded()
            let inside = panel.contentLayoutRect
            var lowest = Double.infinity
            for view in panel.texts + [panel.restartButton] where !view.isHidden {
                let frame = view.convert(view.bounds, to: nil)
                lowest = min(lowest, Double(frame.minY))
                #expect(frame.maxY <= inside.maxY + 0.5, "\(content.permission): \(frame) above \(inside)")
                if let label = view as? NSTextField, let cell = label.cell {
                    let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.bounds.width, height: 10_000))
                    #expect(label.bounds.height >= needed.height - 0.5, "\(content.permission): \(label.stringValue)")
                }
            }
            #expect(lowest >= Double(inside.minY) + 15.5, "\(content.permission): lowest \(lowest) in \(inside)")
        }
    }

    @Test("it is 380 pt wide, shows at the frame it is given and hides; Screen Recording's is taller")
    func frames() {
        let panel = PermissionHelperPanel(bundleURL: Self.bundle, icon: nil)
        panel.setContent(PermissionHelperContent(permission: .accessibility, offersRestart: false))
        let short = panel.size
        #expect(short.width == 380)
        #expect(short.height > 60)
        // Inside the visible frame, as the placement keeps it: AppKit moves a titled window out from under the Dock.
        let visible = NSScreen.main?.visibleFrame ?? .zero
        let frame = ScreenRect(
            x: Double(visible.minX) + 40, y: Double(visible.minY) + 40, width: short.width, height: short.height)
        panel.show(at: frame)
        #expect(panel.isVisible)
        #expect(panel.frame == NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height))
        panel.hide()
        #expect(!panel.isVisible)
        panel.setContent(PermissionHelperContent(permission: .screenRecording, offersRestart: true))
        #expect(panel.size.height > short.height)
    }
}
