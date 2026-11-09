import Foundation

/// The SF Symbols a profile may show (PROF-01, Q4 of slice 8), in the order Settings offers them.
public enum ProfileSymbol {
    /// What a profile shows until the user picks another, and what a symbol outside the list reads as.
    public static let standard = "menubar.rectangle"

    public static let allowed: [String] = [
        standard, "briefcase", "house", "moon", "sun.max", "book", "graduationcap", "gamecontroller", "music.note",
        "film", "airplane", "cup.and.saucer", "person.2", "star", "heart", "leaf", "bolt", "hammer", "paintbrush",
        "display",
    ]

    public static func isAllowed(_ symbol: String) -> Bool {
        allowed.contains(symbol)
    }
}

/// Why a profile's name is refused (PROF-01).
public enum ProfileNameProblem: Error, Equatable, Sendable {
    /// Nothing left once the white space at both ends is gone.
    case empty
    /// More than `ProfileRules.longestName` characters.
    case tooLong
    /// A control character, such as a tab or a line break inside the name.
    case invalidCharacters
}

/// The limits of PROF-01 and PROF-04.
public enum ProfileRules {
    public static let mostProfiles = 50
    public static let longestName = 64
    /// The most keys a profile's arrangement, or its Focus Mode list, holds (PROF-04).
    public static let mostKeys = 500

    /// The name as a profile keeps it, without the white space at both ends, or why it is refused.
    public static func name(_ raw: String) -> Result<String, ProfileNameProblem> {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return .failure(.empty)
        }
        if name.count > longestName {
            return .failure(.tooLong)
        }
        if name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            return .failure(.invalidCharacters)
        }
        return .success(name)
    }
}

/// Which of the temporary arrangements is on (HIDE-14, HIDE-15): the menu bar is away from the active profile until
/// Turn Off or Done applies it again, and no layout is saved meanwhile.
public enum ProfileMode: String, CaseIterable, Sendable {
    case focusMode = "focus-mode"
    case cleanSetup = "clean-setup"
}

/// Where each kind of profile run moves the menu bar (PROF-02, PROF-05, HIDE-14, HIDE-15), from the keys a full reading
/// holds; system items and items macOS locks are never among them and never move.
public enum ProfileTargets {
    /// A switch: the profile's arrangement, with each present key it never held first in `newItemZone` (PROF-05).
    public static func switching(to profile: Profile, present: [ItemKey], newItemZone: Zone) -> Arrangement {
        profile.arrangement.target(present: present, newItemZone: newItemZone)
    }

    /// Focus Mode: the switch's target, with each Visible key that is not on the profile's Focus Mode list moved, in its
    /// order, to the start of Hidden. A listed key whose app does not run is ignored.
    public static func focusMode(_ profile: Profile, present: [ItemKey], newItemZone: Zone) -> Arrangement {
        let base = switching(to: profile, present: present, newItemZone: newItemZone)
        let kept = Set(profile.focusAllowlist)
        return Arrangement(
            visible: base.visible.filter(kept.contains),
            hidden: base.visible.filter { !kept.contains($0) } + base.hidden,
            alwaysHidden: base.alwaysHidden)
    }

    /// Clean Setup: every present key in Always Hidden.
    public static func cleanSetup(present: [ItemKey]) -> Arrangement {
        Arrangement(alwaysHidden: present)
    }
}

/// What the Focus filter asks for (PROF-03, PROF-11): a Focus with NookBar's filter turning on gives its profile, and
/// turning off gives none.
public enum FocusFilterStep: Equatable, Sendable {
    /// Request this profile; remember `storeReturn` as the profile to return to, when it is not nil.
    case request(UUID, storeReturn: UUID?)
    /// Request this profile and forget the one to return to; `firstInstead` when that one was deleted.
    case returnTo(UUID, firstInstead: Bool)
    /// The filter's profile no longer exists: nothing changes.
    case notFound
    /// A Focus ended with nothing to return to.
    case nothing

    /// The step for the filter's profile, `filter` (nil once the Focus ends), the active profile, the one stored to
    /// return to and the profiles in `profiles.json`, in their order.
    public static func next(filter: UUID?, active: UUID?, stored: UUID?, profiles: [UUID]) -> FocusFilterStep {
        guard let filter else {
            guard let stored else { return .nothing }
            if profiles.contains(stored) {
                return .returnTo(stored, firstInstead: false)
            }
            return profiles.first.map { .returnTo($0, firstInstead: true) } ?? .nothing
        }
        guard profiles.contains(filter) else { return .notFound }
        // A second Focus that follows the first keeps the profile the first one left (R3.b).
        return .request(filter, storeReturn: stored == nil ? active : nil)
    }
}

/// Copy Diagnostics' line for the profiles (R9.b): counts and case names only, never a name.
public struct ProfileDiagnostics: Equatable, Sendable {
    public var count: Int
    /// Whether the active profile is locked; nil while none is active.
    public var activeLocked: Bool?
    public var switching: Bool
    public var mode: ProfileMode?
    public var focusFilterReturn: Bool

    public init(count: Int, activeLocked: Bool?, switching: Bool, mode: ProfileMode?, focusFilterReturn: Bool) {
        self.count = count
        self.activeLocked = activeLocked
        self.switching = switching
        self.mode = mode
        self.focusFilterReturn = focusFilterReturn
    }

    public var line: String {
        let active = activeLocked.map { $0 ? "locked" : "unlocked" } ?? "none"
        return "Profiles: \(count), active \(active), switching \(switching ? "yes" : "no"), mode "
            + "\(mode?.rawValue ?? "none"), Focus filter return \(focusFilterReturn ? "set" : "none")"
    }
}
