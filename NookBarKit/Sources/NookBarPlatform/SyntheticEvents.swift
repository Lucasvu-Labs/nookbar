import AppKit
import NookBarCore

/// Whether an event NookBar receives is one it posted itself (HIDE-29): such events carry `SyntheticEvent.tag` in their
/// source user data, and NookBar ignores them, as its icon does a tagged click.
public enum SyntheticEvents {
    public static func isTagged(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.tag
    }
}
