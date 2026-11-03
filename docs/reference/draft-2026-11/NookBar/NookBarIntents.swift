import AppIntents
import NookBarCore
import NookBarUI

// Shortcuts actions and the Focus filter (AUTO-02, PROF-03). They run in Furl's process and use the same model
// as the menu bar.

nonisolated struct ToggleHiddenItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Hidden Items"
    static let description = IntentDescription("Shows Furl's hidden menu bar items, or hides them again.")

    @MainActor
    func perform() async throws -> some IntentResult {
        FurlRuntime.model.toggleHiddenFromUser()
        return .result()
    }
}

struct ShowAllItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Show All Menu Bar Items"
    static let description = IntentDescription("Shows every menu bar item for a while, the always-hidden ones too.")

    @Parameter(title: "Seconds", default: 10, inclusiveRange: (1, 3600))
    var seconds: Int

    @MainActor
    func perform() async throws -> some IntentResult {
        FurlRuntime.model.showAll(for: TimeInterval(seconds))
        return .result()
    }
}

nonisolated struct OpenQuickSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Quick Search"
    static let description = IntentDescription("Opens Furl's search for menu bar items.")

    @MainActor
    func perform() async throws -> some IntentResult {
        FurlRuntime.model.openQuickSearch()
        return .result()
    }
}

struct SwitchProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Menu Bar Profile"
    static let description = IntentDescription("Moves menu bar items into a profile's layout.")

    @Parameter(title: "Profile")
    var profile: ProfileEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        await FurlRuntime.model.switchProfile(id: profile.id)
        return .result()
    }
}

/// A Focus filter: while the Focus is on, Furl uses the chosen profile; when it ends, the previous one returns.
struct FurlFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Set Menu Bar Profile"
    static let description = IntentDescription("Switches Furl to a profile while this Focus is on.")

    @Parameter(title: "Profile")
    var profile: ProfileEntity?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(profile?.name ?? "No profile")")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await FurlRuntime.model.focusFilter(profileID: profile?.id)
        return .result()
    }
}

nonisolated struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

nonisolated struct ProfileQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        FurlRuntime.model.profiles.filter { identifiers.contains($0.id) }.map {
            ProfileEntity(id: $0.id, name: $0.name)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProfileEntity] {
        FurlRuntime.model.profiles.map { ProfileEntity(id: $0.id, name: $0.name) }
    }
}

nonisolated struct FurlShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleHiddenItemsIntent(), phrases: ["Toggle hidden items in \(.applicationName)"],
            shortTitle: "Toggle Hidden Items", systemImageName: "menubar.rectangle")
        AppShortcut(
            intent: OpenQuickSearchIntent(), phrases: ["Search the menu bar with \(.applicationName)"],
            shortTitle: "Quick Search", systemImageName: "magnifyingglass")
    }
}
