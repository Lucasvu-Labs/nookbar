import Foundation
import NookBarCore
import Observation

/// What Settings › Profiles says after the user's last action there, or after a Focus (R1, R3, R4 of
/// SPEC-FURL-2026-11-09-010). Names in it are for Settings only: never logged.
public enum ProfileMessage: Equatable, Sendable {
    case name(ProfileNameProblem)
    /// 50 profiles already.
    case limitReached
    /// The profile in use cannot be deleted.
    case activeProfile
    /// A switch, a mode or New Profile was refused for this reason (PROF-09).
    case refused(ArrangeReason)
    case importFailed(ProfileImportError)
    /// The file could not be read or written for another reason, as when it is gone.
    case fileFailed
    case imported(Int)
    case exported(Int)
    /// The Focus filter's profile to return to was deleted, so NookBar went to this one, the first (PROF-11).
    case returnedToFirst(String)
    /// A Focus asked for a profile that no longer exists (PROF-03).
    case focusFilterMissing
}

/// What became of a Focus filter's `perform()` (PROF-03): `notFound` makes the filter report it.
public enum FocusFilterOutcome: Equatable, Sendable {
    case done
    case notFound
}

/// The Focus filter's values on their way to `ProfilesController.focusFilter` (PROF-03; R3 of SPEC-FURL-2026-11-09-010):
/// a value that comes before launching ends waits, and only the last one runs once it ends; a profile that NookBar does
/// not hold is not found at once, also then (R3.e).
public final class FocusFilterInbox {
    private var handler: ((UUID?) -> FocusFilterOutcome)?
    private var waiting: UUID??
    private var known: (() -> [UUID])?

    public init() {}

    /// The IDs of the profiles NookBar holds, from the runtime's model once it is built.
    public func knowProfiles(_ known: @escaping () -> [UUID]) {
        self.known = known
    }

    /// Launching has ended: the value that waits runs now, and later ones run at once.
    public func connect(_ handler: @escaping (UUID?) -> FocusFilterOutcome) {
        self.handler = handler
        if let waiting {
            self.waiting = nil
            _ = handler(waiting)
        }
    }

    /// A `perform()`: what the handler made of it, or `done` while it waits for launching to end.
    public func deliver(_ id: UUID?) -> FocusFilterOutcome {
        if let handler {
            return handler(id)
        }
        if let id, let known, !known().contains(id) {
            return .notFound
        }
        waiting = .some(id)
        return .done
    }
}

/// What Settings › Profiles says while no profile is in use (R1, R1.g): the next reading the gate records saves
/// Everyday, unless NookBar holds 50 profiles already.
public enum NoProfileInUse: Equatable, Sendable {
    case everydayNext
    case limitReached
}

/// What the icon's menu shows of the profiles (R2.j): each profile with the one in use checked, the mode that is on, and
/// what each item does.
public struct ProfileMenu {
    public struct Entry: Equatable, Sendable {
        public var id: UUID
        /// For the menu only: never logged.
        public var name: String
        public var symbol: String
        public var active: Bool

        public init(id: UUID, name: String, symbol: String, active: Bool) {
            self.id = id
            self.name = name
            self.symbol = symbol
            self.active = active
        }
    }

    public var entries: [Entry]
    public var mode: ProfileMode?
    public var choose: (UUID) -> Void
    public var toggleFocusMode: () -> Void
    /// Starts Clean Setup, or ends it while it is on.
    public var cleanSetup: () -> Void

    public init(
        entries: [Entry], mode: ProfileMode?, choose: @escaping (UUID) -> Void,
        toggleFocusMode: @escaping () -> Void, cleanSetup: @escaping () -> Void
    ) {
        self.entries = entries
        self.mode = mode
        self.choose = choose
        self.toggleFocusMode = toggleFocusMode
        self.cleanSetup = cleanSetup
    }
}

/// What the log says about the profiles (R9 of slice 8): case names and counts, never a name, symbol or key.
public enum ProfileEvent: Equatable, Sendable {
    case created
    case duplicated
    case renamed
    case deleted
    case locked(Bool)
    case imported(Int)
    case importRefused(String)
    case exported(Int)
    case focusFilter(String)

    public var logLine: String {
        switch self {
        case .created: "Asked to save the menu bar as a new profile"
        case .duplicated: "Duplicated a profile"
        case .renamed: "Renamed a profile"
        case .deleted: "Deleted a profile"
        case .locked(let locked): locked ? "Locked a profile" : "Unlocked a profile"
        case .imported(let count): "Imported \(count) \(count == 1 ? "profile" : "profiles")"
        case .importRefused(let reason): "Refused a file of profiles: \(reason)"
        case .exported(let count): "Exported \(count) \(count == 1 ? "profile" : "profiles")"
        case .focusFilter(let step): "Focus filter: \(step)"
        }
    }
}

/// Settings › Profiles and the icon's menu (PROF-01, PROF-03, PROF-04, PROF-11, HIDE-14, HIDE-15; R1, R3, R4, R6 of
/// SPEC-FURL-2026-11-09-010): it checks names and limits, edits the profiles through `LayoutController`, the one writer
/// of `profiles.json`, reads and writes the files of Import… and Export…, and turns a Focus filter's profile into a
/// request with the profile to return to, which `settings.json` keeps.
@Observable
public final class ProfilesController {
    public private(set) var message: ProfileMessage?

    /// Opens Settings › Profiles, where a refused request from the menu or a shortcut says why (Q9).
    @ObservationIgnored public var onNeedsAttention: (() -> Void)?
    /// A profile was deleted: its shortcut goes too (SEARCH-09).
    @ObservationIgnored public var onDeleted: ((UUID) -> Void)?
    @ObservationIgnored public var onEvent: ((ProfileEvent) -> Void)?

    @ObservationIgnored public let layout: LayoutController
    @ObservationIgnored private let settings: any SettingsStoring
    @ObservationIgnored private let files: any ProfileFileAccessing
    @ObservationIgnored private let newID: () -> UUID

    public init(
        layout: LayoutController, settings: any SettingsStoring, files: any ProfileFileAccessing,
        newID: @escaping () -> UUID = { UUID() }
    ) {
        self.layout = layout
        self.settings = settings
        self.files = files
        self.newID = newID
    }

    public var profiles: [Profile] {
        layout.profiles?.profiles ?? []
    }

    public var active: Profile? {
        layout.profiles?.active
    }

    /// Why no row is Active, while none is (R1, R1.g).
    public var noProfileInUse: NoProfileInUse? {
        guard active == nil else { return nil }
        return profiles.count >= ProfileRules.mostProfiles ? .limitReached : .everydayNext
    }

    // MARK: - Switching (R2)

    /// Asks for profile `id`; a refusal from the menu or a shortcut opens Settings › Profiles, which says why (Q9).
    @discardableResult
    public func request(_ id: UUID, source: ProfileRequestSource) -> ProfileRequestResult {
        let result = layout.requestProfile(id, source: source)
        if case .refused(let reason) = result {
            refuse(reason, from: source)
        }
        return result
    }

    /// Focus Mode from Settings, the icon's menu (or a widget), its shortcut or an outside command, which say why it is
    /// refused as a request does (Q9); the refusal comes back too, for the caller of an outside command (R5 of slice 12).
    @discardableResult
    public func toggleFocusMode(from source: ProfileRequestSource = .settings) -> ArrangeReason? {
        setFocusMode(layout.comingMode != .focusMode, from: source)
    }

    @discardableResult
    public func setFocusMode(_ on: Bool, from source: ProfileRequestSource = .settings) -> ArrangeReason? {
        guard let refusal = layout.setFocusMode(on) else { return nil }
        refuse(refusal, from: source)
        return refusal
    }

    public func startCleanSetup(from source: ProfileRequestSource = .settings) {
        if let refusal = layout.startCleanSetup() {
            refuse(refusal, from: source)
        }
    }

    public func endCleanSetup(from source: ProfileRequestSource = .settings) {
        if let refusal = layout.endCleanSetup() {
            refuse(refusal, from: source)
        }
    }

    /// The refusal's notice; from the menu or a shortcut, Settings › Profiles opens to show it (Q9). A Focus filter's
    /// opens no window.
    private func refuse(_ reason: ArrangeReason, from source: ProfileRequestSource) {
        message = .refused(reason)
        if source == .menu || source == .shortcut {
            onNeedsAttention?()
        }
    }

    // MARK: - The profiles (R1)

    /// New Profile: refused for a bad name, at 50 profiles or under PROF-09's conditions; otherwise the bar as it is
    /// becomes the profile in use once it is read with every zone shown.
    @discardableResult
    public func create(name: String, symbol: String) -> ProfileMessage? {
        let checked: String
        switch ProfileRules.name(name) {
        case .failure(let problem):
            return say(.name(problem))
        case .success(let kept):
            checked = kept
        }
        guard profiles.count < ProfileRules.mostProfiles else { return say(.limitReached) }
        if let refusal = layout.newProfile(
            ProfileDraft(name: checked, symbol: ProfileSymbol.isAllowed(symbol) ? symbol : ProfileSymbol.standard))
        {
            return say(.refused(refusal))
        }
        message = nil
        onEvent?(.created)
        return nil
    }

    @discardableResult
    public func rename(_ id: UUID, to name: String) -> ProfileMessage? {
        switch ProfileRules.name(name) {
        case .failure(let problem):
            return say(.name(problem))
        case .success(let kept):
            message = nil
            layout.updateProfiles { $0 = $0.updating(id) { $0.name = kept } }
            onEvent?(.renamed)
            return nil
        }
    }

    /// A symbol outside the list changes nothing.
    public func setSymbol(_ id: UUID, _ symbol: String) {
        guard ProfileSymbol.isAllowed(symbol) else { return }
        layout.updateProfiles { $0 = $0.updating(id) { $0.symbol = symbol } }
    }

    public func setLocked(_ id: UUID, _ locked: Bool) {
        guard layout.profiles?.profile(id)?.locked != locked else { return }
        layout.updateProfiles { $0 = $0.updating(id) { $0.locked = locked } }
        onEvent?(.locked(locked))
    }

    /// Duplicates profile `id` with a fresh UUID, `"<base> Copy"` within 64 characters, `locked = false`, and
    /// preserved symbol, allowlist, arrangement and appearance (`SPEC-003` R4).
    @discardableResult
    public func duplicate(_ id: UUID) -> ProfileMessage? {
        guard let source = layout.profiles?.profile(id) else { return nil }
        guard profiles.count < ProfileRules.mostProfiles else { return say(.limitReached) }
        let copy = Profile(
            id: newID(),
            name: ProfileRules.duplicateName(of: source.name),
            symbol: source.symbol,
            locked: false,
            focusAllowlist: source.focusAllowlist,
            arrangement: source.arrangement,
            unplaced: [],
            appearance: source.appearance)
        message = nil
        layout.updateProfiles { set in
            if let index = set.profiles.firstIndex(where: { $0.id == id }) {
                set.profiles.insert(copy, at: index + 1)
            } else {
                set.profiles.append(copy)
            }
        }
        onEvent?(.duplicated)
        return nil
    }

    /// Saves `appearance` onto profile `id` (`SPEC-FURL-2026-11-18-002` R4).
    public func saveAppearance(_ appearance: ProfileAppearance, to id: UUID) {
        guard layout.profiles?.profile(id)?.appearance != appearance else { return }
        layout.updateProfiles { $0 = $0.updating(id) { $0.appearance = appearance } }
    }

    /// Clears any bundled `ProfileAppearance` from profile `id` (`SPEC-FURL-2026-11-18-002` R4).
    public func clearProfileAppearance(_ id: UUID) {
        guard layout.profiles?.profile(id)?.appearance != nil else { return }
        layout.updateProfiles { $0 = $0.updating(id) { $0.appearance = nil } }
    }

    /// Whether Delete… may remove profile `id`: never the one in use, the one asked for, or the one a switch moves to
    /// (Q2; R1, R2).
    public func canDelete(_ id: UUID) -> Bool {
        id != layout.profiles?.activeProfile && id != layout.requestedProfile && id != layout.switchingTo
    }

    /// Deletes profile `id` once the user confirmed it, with its shortcut; the profile in use cannot be deleted (Q2).
    @discardableResult
    public func delete(_ id: UUID) -> ProfileMessage? {
        guard layout.profiles?.profile(id) != nil else { return nil }
        guard canDelete(id) else {
            return say(.activeProfile)
        }
        message = nil
        layout.updateProfiles { $0.profiles.removeAll { $0.id == id } }
        onDeleted?(id)
        onEvent?(.deleted)
        return nil
    }

    /// Adds `key` to the Focus Mode list of the profile in use, or takes it off (HIDE-14); it counts from the next time
    /// Focus Mode turns on.
    public func setKept(_ key: ItemKey, _ kept: Bool) {
        guard !key.isOwnItem, let active else { return }
        layout.updateProfiles { set in
            set = set.updating(active.id) { profile in
                var list = profile.focusAllowlist.filter { $0 != key }
                if kept, list.count < ProfileRules.mostKeys {
                    list.append(key)
                }
                profile.focusAllowlist = list
            }
        }
    }

    // MARK: - Import and export (R4)

    /// Import…: the file the user picked, all or nothing; the profiles join with new IDs and none is in use or moves.
    public func importProfiles(from url: URL) {
        let data: Data
        do {
            data = try files.read(url, limit: ProfileTransfer.largestFile)
        } catch let error as ProfileImportError {
            refuseImport(error)
            return
        } catch {
            say(.fileFailed)
            onEvent?(.importRefused("file"))
            return
        }
        switch ProfileTransfer.profiles(in: data, existing: profiles.count, newID: newID) {
        case .failure(let error):
            refuseImport(error)
        case .success(let imported):
            layout.updateProfiles { $0.profiles += imported }
            say(.imported(imported.count))
            onEvent?(.imported(imported.count))
        }
    }

    private func refuseImport(_ error: ProfileImportError) {
        say(.importFailed(error))
        onEvent?(.importRefused(error.logName))
    }

    /// Export…: every profile into the file the user picked.
    public func exportProfiles(to url: URL) {
        let all = profiles
        do {
            try files.write(try ProfileTransfer.export(all), to: url)
            say(.exported(all.count))
            onEvent?(.exported(all.count))
        } catch {
            say(.fileFailed)
        }
    }

    // MARK: - The Focus filter (R3)

    /// A Focus filter's `perform()`: `id` is its profile while a Focus with it is on, nil once it ends or when it names
    /// none. A refusal stores nothing and opens no window.
    @discardableResult
    public func focusFilter(_ id: UUID?) -> FocusFilterOutcome {
        let set = layout.profiles
        let step = FocusFilterStep.next(
            filter: id, active: set?.active?.id, stored: settings.settings.profiles.focusFilterReturn,
            profiles: set?.profiles.map(\.id) ?? [])
        switch step {
        case .nothing:
            onEvent?(.focusFilter("nothing"))
            return .done
        case .notFound:
            say(.focusFilterMissing)
            onEvent?(.focusFilter("not-found"))
            return .notFound
        case .request(let profile, let storeReturn):
            if let block = layout.switchBlock {
                say(.refused(block))
                onEvent?(.focusFilter("refused \(block.name)"))
                return .done
            }
            if let storeReturn {
                storeFocusFilterReturn(storeReturn)
            }
            onEvent?(.focusFilter("on"))
            request(profile, source: .focusFilter)
            return .done
        case .returnTo(let profile, let firstInstead):
            if let block = layout.switchBlock {
                say(.refused(block))
                onEvent?(.focusFilter("refused \(block.name)"))
                return .done
            }
            storeFocusFilterReturn(nil)
            onEvent?(.focusFilter(firstInstead ? "off, first profile" : "off"))
            request(profile, source: .focusFilter)
            if firstInstead, let name = layout.profiles?.profile(profile)?.name {
                say(.returnedToFirst(name))
            }
            return .done
        }
    }

    /// Written at once, so that a quit or a crash keeps it (PROF-11).
    private func storeFocusFilterReturn(_ id: UUID?) {
        var changed = settings.settings
        changed.profiles.focusFilterReturn = id
        guard changed != settings.settings else { return }
        settings.update(changed)
        settings.flush()
    }

    // MARK: - What the menu and Copy Diagnostics read

    /// The icon's menu; nil while there is no profile.
    public var menu: ProfileMenu? {
        let all = profiles
        guard !all.isEmpty else { return nil }
        let activeID = layout.profiles?.active?.id
        return ProfileMenu(
            entries: all.map {
                ProfileMenu.Entry(id: $0.id, name: $0.name, symbol: $0.symbol, active: $0.id == activeID)
            },
            mode: layout.comingMode,
            choose: { [weak self] id in self?.request(id, source: .menu) },
            toggleFocusMode: { [weak self] in self?.toggleFocusMode(from: .menu) },
            cleanSetup: { [weak self] in
                guard let self else { return }
                if self.layout.comingMode == .cleanSetup {
                    self.endCleanSetup(from: .menu)
                } else {
                    self.startCleanSetup(from: .menu)
                }
            })
    }

    /// Copy Diagnostics' line (R9.b): counts and case names only.
    public var diagnostics: ProfileDiagnostics {
        ProfileDiagnostics(
            count: profiles.count, activeLocked: active.map(\.locked), switching: layout.requestedProfile != nil,
            mode: layout.mode, focusFilterReturn: settings.settings.profiles.focusFilterReturn != nil)
    }

    /// The rows of Focus Mode's list (HIDE-14): the Visible items of the profile in use, then the listed items it has
    /// elsewhere, each named from the last full reading when it holds the item.
    public var focusRows: [ArrangementRow] {
        guard let active else { return [] }
        let reading = layout.lastFullReading
        var keys = active.arrangement.visible.filter { !$0.isOwnItem }
        keys += active.focusAllowlist.filter { !$0.isOwnItem && !keys.contains($0) }
        return keys.map { key in
            let index = reading?.identities.firstIndex(of: .stable(key))
            let appName = index.flatMap { reading?.items[$0].appName } ?? key.bundleIdentifier
            return ArrangementRow(key: key, appName: appName, itemName: key.name)
        }
    }

    /// Clears the message, as when the pane closes.
    public func clearMessage() {
        message = nil
    }

    @discardableResult
    private func say(_ message: ProfileMessage) -> ProfileMessage {
        self.message = message
        return message
    }
}

/// A rule's Switch profile (R6 of slice 9): the same request as Settings', from the source `rule`, whose refusal opens no
/// window.
extension ProfilesController: RuleProfileSwitching {
    public var ruleProfiles: [(id: UUID, name: String)] {
        profiles.map { ($0.id, $0.name) }
    }

    public var activeRuleProfileID: UUID? {
        layout.requestedProfile ?? active?.id
    }

    public func requestForRule(_ id: UUID) -> ProfileRequestResult {
        request(id, source: .rule)
    }
}
