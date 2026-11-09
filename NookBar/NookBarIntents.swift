import AppIntents
import Foundation
import NookBarUI

// NookBar's Focus filter (PROF-03, PROF-11; R3 and D6 of SPEC-FURL-2026-11-09-010). App Intents live in the app target
// next to the composition root and only call its model (ADR-FURL-2026-10-22-004). macOS performs the filter when a
// Focus that has it turns on, with its profile, and again with the default values, no profile, once the values are no
// longer relevant, as when the Focus ends (WWDC22, "Meet Focus filters").

/// A profile as App Intents shows it in the filter's parameter.
nonisolated struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Menu Bar Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String
    let symbol: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: DisplayRepresentation.Image(systemName: symbol))
    }
}

/// The profiles of `profiles.json`, as the running NookBar has them.
nonisolated struct ProfileQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        await FocusFilterBridge.profiles().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ProfileEntity] {
        await FocusFilterBridge.profiles()
    }
}

/// While a Focus with this filter is on, NookBar uses its profile; when the Focus ends, the profile in use before it
/// comes back (PROF-03, PROF-11). On the main actor, as the app target is, since its parameter is stored.
struct NookBarFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Set Menu Bar Profile"
    static let description: IntentDescription? = IntentDescription(
        "Switches NookBar to a profile while this Focus is on, and back when it ends.")

    @Parameter(title: "Profile")
    var profile: ProfileEntity?

    var displayRepresentation: DisplayRepresentation {
        if let profile {
            return DisplayRepresentation(title: "\(profile.name)")
        }
        return DisplayRepresentation(title: "No profile")
    }

    func perform() async throws -> some IntentResult {
        try await FocusFilterBridge.deliver(profile?.id)
        return .result()
    }
}

/// Between App Intents and the runtime: the profiles the query lists, and what a `perform()` does once launching has
/// ended. A `perform()` that comes earlier, as when macOS opens NookBar for it, waits in `inbox` until then.
@MainActor
enum FocusFilterBridge {
    private static var list: () -> [ProfileEntity] = { [] }
    private static let inbox = FocusFilterInbox()

    static func profiles() -> [ProfileEntity] {
        list()
    }

    /// The profiles to list, from the runtime's model; a filter value for another one is not found from now on.
    static func listProfiles(_ list: @escaping () -> [ProfileEntity]) {
        self.list = list
        inbox.knowProfiles { list().map(\.id) }
    }

    /// The runtime is ready: a filter value that came before runs now, and later ones run at once.
    static func connect(_ handler: @escaping (UUID?) -> FocusFilterOutcome) {
        inbox.connect(handler)
    }

    /// The filter's value now, as macOS has it: nil when macOS cannot say, `.some(nil)` while no profile is set, as
    /// when no Focus with the filter is on.
    static func current() async -> UUID?? {
        guard let filter = try? await NookBarFocusFilter.current else { return nil }
        return .some(filter.profile?.id)
    }

    /// A `perform()`; a profile that no longer exists makes the filter report it, also before launching ends (R3.e).
    static func deliver(_ id: UUID?) throws {
        if inbox.deliver(id) == .notFound {
            throw SetFocusFilterIntentError.notFound
        }
    }
}
