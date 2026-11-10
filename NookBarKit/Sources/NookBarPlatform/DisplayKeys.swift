import AppKit
import NookBarCore

/// The UUID macOS gives each display, by which NookBar keeps what it remembers of it (HIDE-09, R3 of slice 10):
/// `CGDisplayCreateUUIDFromDisplayID`, public since macOS 10.4, comes back the same when the display is plugged in
/// again. The key is never logged or copied (DIAG-03).
public enum DisplayKeys {
    /// `screen`'s key, nil when macOS gives it no display number or no UUID.
    @MainActor
    public static func key(of screen: NSScreen) -> DisplayKey? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return key(ofDisplay: number.uint32Value)
    }

    /// The key of the display `displayID` names, nil when macOS knows no such display.
    public static func key(ofDisplay displayID: UInt32) -> DisplayKey? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
            let text = CFUUIDCreateString(nil, uuid) as String?
        else { return nil }
        return DisplayKey(uuid: text)
    }
}
