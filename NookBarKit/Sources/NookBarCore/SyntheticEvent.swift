import Foundation

/// What marks the events NookBar posts itself (HIDE-29 in `docs/specs/nookbar-v1.md`).
public enum SyntheticEvent {
    /// The value NookBar writes to `kCGEventSourceUserData` on every event it posts, and ignores on the events it reads:
    /// ASCII "NOOK".
    public static let tag: Int64 = 0x4E4F_4F4B
}
