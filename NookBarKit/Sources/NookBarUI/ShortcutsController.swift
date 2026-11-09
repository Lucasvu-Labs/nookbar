import Foundation
import NookBarCore
import Observation

/// What the log says about the shortcuts: counts, case names, status codes and durations only (SEARCH-11, R9).
public enum ShortcutEvent: Equatable, Sendable {
    /// A pass of registering: how many work, and each that does not with its action's name and status.
    case registered(working: Int, failed: [String])
    case pressed(action: String, milliseconds: Double)
    case latency(String)
    case iconHidden(Bool)

    public var logLine: String {
        switch self {
        case .registered(let working, let failed):
            failed.isEmpty
                ? "Registered \(working) shortcuts"
                : "Registered \(working) shortcuts; not registered: \(failed.joined(separator: ", "))"
        case .pressed(let action, let milliseconds):
            "Shortcut \(action) took effect in \(String(format: "%.1f", milliseconds)) ms"
        case .latency(let line):
            line
        case .iconHidden(let hidden):
            hidden ? "Hid NookBar's icon" : "Showed NookBar's icon"
        }
    }
}

/// A recorded shortcut the rules refused, for its row (R5.d, R5.e).
public struct RecordingRefusal: Equatable, Sendable {
    public var action: ShortcutAction
    public var reason: ShortcutRefusal
}

/// NookBar's global shortcuts (SEARCH-05, SEARCH-06, SEARCH-08, SEARCH-10, HIDE-11, R5–R8, R11, D3): the shortcuts
/// `settings.json` keeps, which of them work and why not, the recorder of Settings › Shortcuts, the presses with their
/// latency, and whether NookBar's icon is hidden. Carbon registers them through a `HotkeyRegistering`.
@Observable
public final class ShortcutsController {
    /// Why the icon may not be hidden now (R11.b).
    public enum IconRefusal: Equatable, Sendable {
        case noShortcut
    }

    public private(set) var statuses: [ShortcutAction: ShortcutStatus] = [:]
    /// The action whose shortcut the recorder takes; every global shortcut is unregistered meanwhile (R5.c).
    public private(set) var recording: ShortcutAction?
    /// The last recorded shortcut refused, under its action's row, until the next recording.
    public private(set) var refusal: RecordingRefusal?
    /// Why turning the icon off was refused, shown under its toggle.
    public private(set) var iconRefusal: IconRefusal?
    /// Whether NookBar's icon is hidden now: the setting, while Show or Hide NookBar's Icon has a working shortcut
    /// (R11).
    public private(set) var iconHidden = false

    /// Runs a pressed action and returns once it took effect (R7); the composition root sets it.
    @ObservationIgnored public var perform: ((ShortcutAction) async -> Void)?
    @ObservationIgnored public var onEvent: ((ShortcutEvent) -> Void)?
    /// Hides or shows NookBar's icon (R11).
    @ObservationIgnored public var onIconHiddenChange: ((Bool) -> Void)?

    @ObservationIgnored private let settings: any SettingsStoring
    @ObservationIgnored private let registrar: any HotkeyRegistering
    @ObservationIgnored private var actionsByID: [UInt32: ShortcutAction] = [:]
    @ObservationIgnored private var samples: [String: [Double]] = [:]
    @ObservationIgnored private var started = false

    public init(settings: any SettingsStoring, registrar: any HotkeyRegistering) {
        self.settings = settings
        self.registrar = registrar
        registrar.onPress = { [weak self] id, time in
            self?.press(id: id, eventTime: time)
        }
    }

    /// The shortcuts as `settings.json` keeps them.
    public var bindings: ShortcutBindings {
        access(keyPath: \.statuses)
        return settings.settings.shortcuts
    }

    /// Registers every shortcut, as at launch (SEARCH-10).
    public func start() {
        started = true
        registerAll()
    }

    /// Reads the shortcuts again, as after Reset All Settings, and registers them anew.
    public func reloadSettings() {
        recording = nil
        refusal = nil
        iconRefusal = nil
        if started {
            registerAll()
        }
    }

    /// Drops the shortcuts of profiles not in `ids`, as when a profile is deleted, with no warning (SEARCH-09, R8.c);
    /// nothing goes while `profiles.json` could not be read, so that a file set aside costs no shortcut (R8.e).
    public func pruneProfiles(keeping ids: Set<UUID>, profilesWereRead: Bool) {
        guard profilesWereRead else { return }
        var changed = settings.settings
        changed.shortcuts.removeProfiles(notIn: ids)
        guard changed != settings.settings else { return }
        settings.update(changed)
        if started {
            registerAll()
        }
    }

    // MARK: - Recording (R5)

    /// Starts recording `action`'s shortcut: every global shortcut is unregistered until the recording ends, so that
    /// the keys reach the recorder (R5.c).
    public func beginRecording(_ action: ShortcutAction) {
        recording = action
        refusal = nil
        registrar.unregisterAll()
        actionsByID = [:]
    }

    /// Escape: the recording ends and the old shortcut stays (R5.b).
    public func cancelRecording() {
        guard recording != nil else { return }
        recording = nil
        registerAll()
    }

    /// The keys the recorder took: refused with a reason, the recording going on, or saved and registered.
    @discardableResult
    public func record(_ combo: KeyCombo) -> ShortcutRefusal? {
        guard let action = recording else { return nil }
        if let reason = ShortcutRules.refusal(of: combo, for: action, among: settings.settings.shortcuts) {
            refusal = RecordingRefusal(action: action, reason: reason)
            return reason
        }
        recording = nil
        refusal = nil
        save(combo, for: action)
        return nil
    }

    /// Delete: the shortcut is cleared and the recording ends (R5.b).
    public func clearRecording() {
        guard let action = recording else { return }
        recording = nil
        refusal = nil
        save(nil, for: action)
    }

    /// Clears an item's shortcut from its row.
    public func clear(_ action: ShortcutAction) {
        save(nil, for: action)
    }

    private func save(_ combo: KeyCombo?, for action: ShortcutAction) {
        var changed = settings.settings
        changed.shortcuts.set(combo, for: action)
        // Clearing the icon's own shortcut shows the icon for good (R11).
        if action == .hideIcon, combo == nil {
            changed.menuBar.iconHidden = false
        }
        if changed != settings.settings {
            settings.update(changed)
        }
        registerAll()
    }

    // MARK: - Registering (R8)

    /// Unregisters everything, then registers each shortcut that is not a duplicate of an earlier one and passes the
    /// rules, noting each one's status; one that fails leaves the others registered (R8.d).
    private func registerAll() {
        registrar.unregisterAll()
        actionsByID = [:]
        let bindings = settings.settings.shortcuts
        let duplicates = bindings.duplicates
        let system = Set(registrar.systemShortcuts())
        var found: [ShortcutAction: ShortcutStatus] = [:]
        var nextID: UInt32 = 1
        for (action, combo) in bindings.all {
            if let earlier = duplicates[action] {
                found[action] = .duplicate(of: earlier)
                continue
            }
            if let reason = ShortcutRules.usable(combo) {
                found[action] = .notAllowed(reason)
                continue
            }
            let id = nextID
            nextID += 1
            let status = registrar.register(combo, id: id)
            if status == 0 {
                actionsByID[id] = action
                found[action] = system.contains(combo) ? .sharedWithMacOS : .registered
            } else {
                found[action] = .refused(status)
            }
        }
        statuses = found
        let failed = bindings.all.compactMap { action, _ -> String? in
            guard let status = found[action], !status.works else { return nil }
            return "\(action.logName) \(status.logName)"
        }
        onEvent?(.registered(working: found.values.count(where: \.works), failed: failed))
        updateIcon()
    }

    // MARK: - Pressing (R7)

    /// A press: its action runs, and the time from the event's time stamp until it took effect is kept.
    func press(id: UInt32, eventTime: Double) {
        guard recording == nil, let action = actionsByID[id] else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.perform?(action)
            let milliseconds = (self.registrar.now - eventTime) * 1000
            self.samples[action.logName, default: []].append(milliseconds)
            self.onEvent?(.pressed(action: action.logName, milliseconds: milliseconds))
        }
    }

    /// The latency of each action pressed since launch or the last reset, as the log's summary lines (R7); none for an
    /// action never pressed (R7.d). Items' shortcuts share one line, `item`.
    public func latencyLines(label: String = "Shortcut latency") -> [String] {
        (ShortcutAction.actions.map(\.logName) + ["item"]).compactMap { name in
            LatencySummary(samples[name] ?? []).map { $0.line(for: name, label: label) }
        }
    }

    /// The ID a working shortcut of `action` is registered under, for the Debug bench of `make smoke` (R7).
    public func hotkeyID(for action: ShortcutAction) -> UInt32? {
        actionsByID.first { $0.value == action }?.key
    }

    #if DEBUG
        /// The Debug bench of `make smoke` (R7): `combo` runs `action` until the next registration, held in memory and
        /// never saved; the ID it is registered under, nil when it could not be.
        public func bindForBench(_ combo: KeyCombo, to action: ShortcutAction) -> UInt32? {
            let id = (actionsByID.keys.max() ?? 0) + 1
            guard registrar.register(combo, id: id) == 0 else { return nil }
            actionsByID[id] = action
            return id
        }
    #endif

    /// The summary of one action's presses, nil without any.
    public func latency(of action: ShortcutAction) -> LatencySummary? {
        LatencySummary(samples[action.logName] ?? [])
    }

    /// Forgets the presses so far, so that a measurement counts only its own.
    public func resetLatency() {
        samples = [:]
    }

    /// Quitting: every shortcut is unregistered and the latency summary logged, one line per action pressed.
    public func stop() {
        registrar.unregisterAll()
        actionsByID = [:]
        for line in latencyLines() {
            onEvent?(.latency(line))
        }
    }

    // MARK: - NookBar's icon (R11)

    /// Hides or shows NookBar's icon from Settings; hiding needs a working shortcut for Show or Hide NookBar's Icon
    /// (R11.b).
    @discardableResult
    public func setIconHidden(_ hidden: Bool) -> IconRefusal? {
        // A recording keeps every shortcut unregistered: it ends first, so that the icon's own shortcut is judged as it
        // registers again (R11).
        cancelRecording()
        if hidden, statuses[.hideIcon]?.works != true {
            iconRefusal = .noShortcut
            return .noShortcut
        }
        iconRefusal = nil
        var changed = settings.settings
        changed.menuBar.iconHidden = hidden
        if changed != settings.settings {
            settings.update(changed)
        }
        updateIcon()
        return nil
    }

    /// The shortcut's press: the icon hides or shows again.
    public func toggleIconHidden() {
        setIconHidden(!iconHidden)
    }

    private func updateIcon() {
        let hidden = settings.settings.menuBar.iconHidden && statuses[.hideIcon]?.works == true
        guard hidden != iconHidden else { return }
        iconHidden = hidden
        onIconHiddenChange?(hidden)
        onEvent?(.iconHidden(hidden))
    }

    /// Copy Diagnostics' line (R9.c).
    public var diagnostics: ShortcutDiagnostics {
        let bindings = settings.settings.shortcuts
        let menuBar = settings.settings.menuBar
        return ShortcutDiagnostics(
            actionsBound: ShortcutAction.actions.count { bindings.combo(for: $0) != nil },
            itemShortcuts: bindings.items.count, profileShortcuts: bindings.profiles.count,
            notRegistered: statuses.values.count { !$0.works },
            hover: menuBar.revealOnHover, click: menuBar.revealOnClick, scroll: menuBar.revealOnScroll,
            iconHidden: iconHidden)
    }
}

extension KeyCombo {
    /// The shortcut as Settings and Quick Search show it, Space in the interface's language.
    public var displayText: String {
        keyCode == KeyCode.space ? modifiers.symbols + String(localized: "Space", bundle: .module) : text
    }
}
