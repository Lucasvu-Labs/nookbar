import NookBarCore
import Testing

/// How a Debug or measure build treats NookBar's drags (R7): it records them unless started with `-NookBarDrags post`.
@Suite("Drag mode")
struct DragModeTests {
    @Test("with no argument, or any other value, a Debug or measure build records its drags", .tags(.negative))
    func recordsByDefault() {
        #expect(DragMode(argument: nil) == .record)
        #expect(DragMode(argument: "record") == .record)
        #expect(DragMode(argument: "") == .record)
        #expect(DragMode(argument: "Post") == .record)
        #expect(DragMode(argument: "yes") == .record)
    }

    @Test("only -NookBarDrags post lets it post")
    func postsOnlyWhenAsked() {
        #expect(DragMode(argument: "post") == .post)
    }
}
