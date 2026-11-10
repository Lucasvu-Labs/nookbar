import Foundation
import Testing

/// The command router's closed set (AUTO-06, INV1 of slice 12): no file of the router or of its entrances names a path
/// outside it, such as removing an item, editing or running a rule's command, or exporting data.
@Suite("Command boundaries")
struct CommandBoundaryTests {
    static let files = [
        "NookBarKit/Sources/NookBarUI/CommandRouter.swift", "NookBar/NookBarScripting.swift",
        "NookBar/CommandIntents.swift", "NookBar/CommandBridge.swift",
    ]
    static let forbidden = [
        "removeItem", "delete", "approve", "runCommand", "ShellCommand", "export", "RulesController", "saveEdited",
        "OwnItemsController", "ProfileTransfer", "LayoutController",
    ]

    @Test("the router and its entrances name no path outside the closed set of commands", .tags(.negative))
    func closedSet() throws {
        var problems: [String] = []
        for path in Self.files {
            let text = try String(contentsOf: SourceScan.repository.appending(path: path), encoding: .utf8)
            for token in Self.forbidden where text.contains(token) {
                problems.append("\(path): \(token)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }
}
