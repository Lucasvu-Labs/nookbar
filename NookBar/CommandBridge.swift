import Foundation
import NookBarCore
import NookBarUI

/// Between AppleScript, Shortcuts and links on one side and the command router on the other (AUTO-06; D2 to D5 of
/// slice 12). The router exists from the first command on, so that one coming before NookBar is ready waits in it; the
/// runtime connects its paths once the launch's scan has ended.
@MainActor
enum CommandBridge {
    static let router = CommandRouter()

    /// The items Shortcuts may offer, as Quick Search lists them; nil without Accessibility.
    static var itemList: () -> [(key: ItemKey, name: String)]? = { nil }
    /// False while the last full reading knows an item only by its place, or there is none (R6).
    static var itemsAreNamed: () -> Bool = { false }

    static func perform(_ command: Command, source: CommandSource) async -> CommandResult {
        await router.perform(command, source: source)
    }

    /// Shortcuts' item entities (R6): none while an item is known only by its place.
    static func itemEntities() -> [ItemEntity] {
        guard itemsAreNamed() else { return [] }
        return (itemList() ?? []).map { ItemEntity(id: $0.key.text, name: $0.name) }
    }

    /// A failure in NookBar's words, repeating only the name the caller gave (INV2).
    static func message(for failure: CommandFailure, name: String?) -> String {
        switch failure {
        case .notFound(.item):
            String(format: String(localized: "NookBar found no menu bar item named %@."), name ?? "")
        case .notFound(.profile):
            String(format: String(localized: "NookBar found no profile named %@."), name ?? "")
        case .needsAccessibility:
            String(
                localized:
                    "NookBar needs Accessibility to read and click the menu bar's items. Allow it in NookBar's Settings › Permissions."
            )
        case .clickRefused(let reason):
            reason.text
        case .switchRefused(let reason):
            reason.explanation
        case .notReady:
            String(localized: "NookBar is still starting. Try again in a moment.")
        }
    }
}
