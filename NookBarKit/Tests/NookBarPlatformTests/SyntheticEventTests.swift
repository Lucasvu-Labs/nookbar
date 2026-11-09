import AppKit
import CoreGraphics
import NookBarCore
import NookBarPlatform
import Testing

/// NookBar knows the events it posted itself by their tag, and ignores them (HIDE-29, R7.b).
@Suite("Synthetic events")
struct SyntheticEventTests {
    private func event(tag: Int64?) throws -> NSEvent {
        let made = try #require(
            CGEvent(
                mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: CGPoint(x: 10, y: 10),
                mouseButton: .left))
        if let tag {
            made.setIntegerValueField(.eventSourceUserData, value: tag)
        }
        return try #require(NSEvent(cgEvent: made))
    }

    @Test("an event that carries NookBar's tag is NookBar's own")
    func tagged() throws {
        #expect(SyntheticEvents.isTagged(try event(tag: SyntheticEvent.tag)))
    }

    @Test("an untagged event, or one with another value, is not", .tags(.negative))
    func untagged() throws {
        #expect(!SyntheticEvents.isTagged(try event(tag: nil)))
        #expect(!SyntheticEvents.isTagged(try event(tag: 42)))
    }
}
