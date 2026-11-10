import AppIntents
import Foundation
import NookBarCore
import NookBarUI

// NookBar's Shortcuts actions (AUTO-02, AUTO-07; R3, R6 of slice 12), next to the Focus filter in the app target
// (ADR-FURL-2026-10-22-004). Each one only asks the command router through `CommandBridge` and throws NookBar's own
// words when the command fails.

/// A command's failure as a Shortcuts error, in NookBar's words.
struct CommandIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource {
        LocalizedStringResource(stringLiteral: message)
    }
}

/// Runs `command` from Shortcuts, throwing when it fails.
@MainActor
private func runFromShortcuts(_ command: Command, name: String? = nil) async throws {
    let result = await CommandBridge.perform(command, source: .shortcuts)
    if case .failed(let failure) = result {
        throw CommandIntentError(message: CommandBridge.message(for: failure, name: name))
    }
}

struct ToggleHiddenItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Hidden Items"
    static let description = IntentDescription("Shows or hides the menu bar items in NookBar's Hidden zone.")

    func perform() async throws -> some IntentResult {
        try await runFromShortcuts(.toggle(.hidden))
        return .result()
    }
}

struct ShowAllMenuBarItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Show All Menu Bar Items"
    static let description = IntentDescription(
        "For some seconds, shows every menu bar item NookBar hides, then hides them again.")

    @Parameter(title: "Seconds", default: 10, inclusiveRange: (1, 3600))
    var seconds: Int

    func perform() async throws -> some IntentResult {
        let seconds = min(max(seconds, Command.showSeconds.lowerBound), Command.showSeconds.upperBound)
        try await runFromShortcuts(.show(.alwaysHidden, seconds: seconds))
        return .result()
    }
}

struct OpenQuickSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Quick Search"
    static let description = IntentDescription("Opens NookBar's Quick Search to find a menu bar item by name.")

    func perform() async throws -> some IntentResult {
        try await runFromShortcuts(.openQuickSearch)
        return .result()
    }
}

struct SwitchMenuBarProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Menu Bar Profile"
    static let description = IntentDescription("Arranges the menu bar as one of NookBar's profiles.")

    @Parameter(title: "Profile")
    var profile: ProfileEntity

    func perform() async throws -> some IntentResult {
        try await runFromShortcuts(.switchProfile(.id(profile.id)), name: profile.name)
        return .result()
    }
}

/// A menu bar item Quick Search lists, as Shortcuts keeps it: by its key's text, which stays the same while the item's
/// app names it the same way (R6).
nonisolated struct ItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Menu Bar Item"
    static let defaultQuery = ItemQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// The items Quick Search lists now, only while no item of the last full reading is known only by its position.
nonisolated struct ItemQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ItemEntity] {
        await CommandBridge.itemEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ItemEntity] {
        await CommandBridge.itemEntities()
    }
}

struct ClickMenuBarItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Click Menu Bar Item"
    static let description = IntentDescription("Clicks a menu bar item for you, as Quick Search does.")

    @Parameter(title: "Item")
    var item: ItemEntity

    @Parameter(title: "Right-Click", default: false)
    var secondary: Bool

    func perform() async throws -> some IntentResult {
        guard let key = ItemKey(text: item.id) else {
            let message = await CommandBridge.message(for: .notFound(.item), name: item.name)
            throw CommandIntentError(message: message)
        }
        try await runFromShortcuts(.clickItemKey(key, secondary: secondary), name: item.name)
        return .result()
    }
}

struct NookBarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleHiddenItemsIntent(), phrases: ["Toggle hidden items in \(.applicationName)"],
            shortTitle: "Toggle Hidden Items", systemImageName: "eye")
        AppShortcut(
            intent: OpenQuickSearchIntent(), phrases: ["Search the menu bar with \(.applicationName)"],
            shortTitle: "Quick Search", systemImageName: "magnifyingglass")
    }
}
