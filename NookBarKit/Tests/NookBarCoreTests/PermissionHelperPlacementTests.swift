import NookBarCore
import Testing

/// Where the permission helper sits beside System Settings' window (R5 of SPEC-FURL-2026-11-16-001), in AppKit's
/// screen coordinates (y growing upwards).
@Suite("Permission helper placement")
struct PermissionHelperPlacementTests {
    /// A 1920 × 1080 pt display whose visible frame is 1050 pt high.
    private let display = DisplayMetrics(
        frame: ScreenRect(x: 0, y: 0, width: 1920, height: 1080),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 1920, height: 1050))
    /// A second display to the right of the first.
    private let right = DisplayMetrics(
        frame: ScreenRect(x: 1920, y: 0, width: 1512, height: 982),
        visibleFrame: ScreenRect(x: 1920, y: 0, width: 1512, height: 950))

    @Test("on the right of the window, 12 pt away, top edges level (R5.a)")
    func rightOfTheWindow() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 100, y: 400, width: 680, height: 500), displays: [display])
        #expect(frame == ScreenRect(x: 792, y: 700, width: 340, height: 200))
    }

    @Test("on the left when the window touches the display's right edge (R5.b)")
    func leftWhenNoRoom() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 1240, y: 400, width: 680, height: 500), displays: [display])
        #expect(frame == ScreenRect(x: 888, y: 700, width: 340, height: 200))
    }

    @Test("it follows the window: moved 200 pt right, the helper moves 200 pt right (R5.d)")
    func followsTheWindow() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 300, y: 400, width: 680, height: 500), displays: [display])
        #expect(frame == ScreenRect(x: 992, y: 700, width: 340, height: 200))
    }

    @Test("a window near the top keeps the helper 8 pt inside the visible frame", .tags(.negative))
    func staysInside() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 100, y: 150, width: 680, height: 1000), displays: [display])
        #expect(frame == ScreenRect(x: 792, y: 842, width: 340, height: 200))
    }

    @Test("a window as wide as the display leaves no side free: the helper stays 8 pt inside", .tags(.negative))
    func noRoomEitherSide() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 0, y: 400, width: 1920, height: 500), displays: [display])
        #expect(frame == ScreenRect(x: 1572, y: 700, width: 340, height: 200))
    }

    @Test("a window on the second display places the helper inside that display")
    func secondDisplay() {
        let frame = PermissionHelperPlacement.frame(
            width: 340, height: 200, beside: ScreenRect(x: 2600, y: 300, width: 680, height: 500),
            displays: [display, right])
        #expect(frame == ScreenRect(x: 2248, y: 600, width: 340, height: 200))
    }
}
