import Foundation
import NookBarCore

/// What a command needs from the rest of NookBar (AUTO-06; D2 of slice 12): the composition root gives each path, so
/// that the router reaches only the closed set of commands and only through paths that already exist.
@MainActor
public struct CommandHandlers {
    /// The icon's click path for Hidden or Always hidden (HIDE-06).
    public var toggle: (Zone) async -> Void
    /// A rule's hold on a zone for some seconds (RULE-09).
    public var show: (Zone, Int) -> Void
    /// Hides both zones, as `ZonesController.hideItems()` does.
    public var hide: () -> Void
    public var openSecondaryBar: () async -> Void
    public var openQuickSearch: () -> Void
    public var openSettings: (SettingsSection) -> Void
    /// Focus Mode on or off; the refusal, if any.
    public var toggleFocusMode: (ProfileRequestSource) -> ArrangeReason?
    /// The profiles, by ID and name.
    public var profiles: () -> [(id: UUID, name: String)]
    public var requestProfile: (UUID, ProfileRequestSource) -> ProfileRequestResult
    /// The items NookBar can name, left to right, as Quick Search lists them; nil without Accessibility.
    public var items: () -> [(key: ItemKey, name: String)]?
    /// A click for the user on an item Quick Search lists, which opens no panel.
    public var click: (ItemKey, ClickButton) async -> ClickResult

    public init(
        toggle: @escaping (Zone) async -> Void, show: @escaping (Zone, Int) -> Void, hide: @escaping () -> Void,
        openSecondaryBar: @escaping () async -> Void, openQuickSearch: @escaping () -> Void,
        openSettings: @escaping (SettingsSection) -> Void,
        toggleFocusMode: @escaping (ProfileRequestSource) -> ArrangeReason?,
        profiles: @escaping () -> [(id: UUID, name: String)],
        requestProfile: @escaping (UUID, ProfileRequestSource) -> ProfileRequestResult,
        items: @escaping () -> [(key: ItemKey, name: String)]?,
        click: @escaping (ItemKey, ClickButton) async -> ClickResult
    ) {
        self.toggle = toggle
        self.show = show
        self.hide = hide
        self.openSecondaryBar = openSecondaryBar
        self.openQuickSearch = openQuickSearch
        self.openSettings = openSettings
        self.toggleFocusMode = toggleFocusMode
        self.profiles = profiles
        self.requestProfile = requestProfile
        self.items = items
        self.click = click
    }
}

/// The one entrance of AppleScript, Shortcuts, `nookbar://` links and Settings › Rules' Run (AUTO-01 to AUTO-06; R1 to
/// R5 and R8 of slice 12): it runs only the closed set of `Command`, holds what comes before NookBar is ready and runs
/// it, in order, once ready, and logs each command by kind, source and result, never by name.
@MainActor
public final class CommandRouter {
    private struct Pending {
        let command: Command
        let source: CommandSource
        let continuation: CheckedContinuation<CommandResult, Never>
    }

    /// Each command's line for the log.
    public var onEvent: ((CommandEvent) -> Void)?
    private var handlers: CommandHandlers?
    private var queue = CommandQueue<Pending>()
    /// True once the commands held before `connect` have run; until then a new command waits behind them.
    public private(set) var isReady = false

    public init() {}

    /// NookBar is ready: the commands held run now, in the order they came, and later ones at once.
    public func connect(_ handlers: CommandHandlers) {
        let first = self.handlers == nil
        self.handlers = handlers
        guard first else { return }
        Task { @MainActor in await self.runHeld() }
    }

    /// A link: its command, or nil, logged, when NookBar does not handle it (R1).
    @discardableResult
    public func open(_ link: URL, source: CommandSource = .url) async -> CommandResult? {
        guard let command = Command(link: link) else {
            onEvent?(.ignored(from: source))
            return nil
        }
        return await perform(command, source: source)
    }

    /// Runs `command`, or holds it until NookBar is ready; past `CommandQueue.room` held commands it fails at once with
    /// `notReady` (R5.d).
    @discardableResult
    public func perform(_ command: Command, source: CommandSource) async -> CommandResult {
        guard isReady else {
            return await withCheckedContinuation { continuation in
                if queue.hold(Pending(command: command, source: source, continuation: continuation)) {
                    onEvent?(.held(command.kind, from: source))
                } else {
                    onEvent?(.dropped(command.kind, from: source))
                    continuation.resume(returning: .failed(.notReady))
                }
            }
        }
        return await run(command, source: source)
    }

    private func runHeld() async {
        while true {
            let waiting = queue.drain()
            guard !waiting.isEmpty else { break }
            for pending in waiting {
                pending.continuation.resume(returning: await run(pending.command, source: pending.source))
            }
        }
        isReady = true
    }
}

extension CommandRouter {
    /// Settings › Rules' Run asks for a profile as Settings does; AppleScript, Shortcuts and links as automation, whose
    /// refusal opens no window, since the caller gets it (D2).
    static func requestSource(for source: CommandSource) -> ProfileRequestSource {
        source == .settings ? .settings : .automation
    }

    /// Runs `command` through its path and logs it (R5).
    func run(_ command: Command, source: CommandSource) async -> CommandResult {
        guard let handlers else { return .failed(.notReady) }
        let result: CommandResult
        switch command {
        case .toggle(let zone):
            await handlers.toggle(zone)
            result = .done
        case .show(let zone, let seconds):
            handlers.show(zone, min(max(seconds, Command.showSeconds.lowerBound), Command.showSeconds.upperBound))
            result = .done
        case .hide:
            handlers.hide()
            result = .done
        case .openSecondaryBar:
            await handlers.openSecondaryBar()
            result = .done
        case .openQuickSearch:
            handlers.openQuickSearch()
            result = .done
        case .openSettings(let section):
            handlers.openSettings(section)
            result = .done
        case .toggleFocusMode:
            result =
                switch handlers.toggleFocusMode(Self.requestSource(for: source)) {
                case nil: .done
                case .noAccessibility?: .failed(.needsAccessibility)
                case let reason?: .failed(.switchRefused(reason))
                }
        case .switchProfile(let reference):
            result = switchProfile(reference, source: source, handlers: handlers)
        case .clickItem(let name, let secondary):
            result = await click(named: name, secondary: secondary, handlers: handlers)
        case .clickItemKey(let key, let secondary):
            result = await click(key: key, secondary: secondary, handlers: handlers)
        case .listItems:
            result = handlers.items().map { .items($0.map(\.name)) } ?? .failed(.needsAccessibility)
        }
        onEvent?(.ran(command.kind, from: source, result: result))
        return result
    }

    private func switchProfile(
        _ reference: ProfileReference, source: CommandSource, handlers: CommandHandlers
    ) -> CommandResult {
        let profiles = handlers.profiles()
        let id: UUID? =
            switch reference {
            case .id(let wanted): profiles.contains { $0.id == wanted } ? wanted : nil
            case .name(let name): NameMatch.choose(name, among: profiles)
            }
        guard let id else { return .failed(.notFound(.profile)) }
        switch handlers.requestProfile(id, Self.requestSource(for: source)) {
        case .accepted: return .done
        case .unknownProfile: return .failed(.notFound(.profile))
        case .refused(.noAccessibility): return .failed(.needsAccessibility)
        case .refused(let reason): return .failed(.switchRefused(reason))
        }
    }

    private func click(named name: String, secondary: Bool, handlers: CommandHandlers) async -> CommandResult {
        guard let items = handlers.items() else { return .failed(.needsAccessibility) }
        guard let key = NameMatch.choose(name, among: items.map { (id: $0.key, name: $0.name) }) else {
            return .failed(.notFound(.item))
        }
        return await click(key, secondary: secondary, handlers: handlers)
    }

    private func click(key: ItemKey, secondary: Bool, handlers: CommandHandlers) async -> CommandResult {
        guard let items = handlers.items() else { return .failed(.needsAccessibility) }
        guard items.contains(where: { $0.key == key }) else { return .failed(.notFound(.item)) }
        return await click(key, secondary: secondary, handlers: handlers)
    }

    private func click(_ key: ItemKey, secondary: Bool, handlers: CommandHandlers) async -> CommandResult {
        switch await handlers.click(key, secondary ? .right : .left) {
        case .clicked: .done
        case .refused(.noAccessibility), .failed(.noAccessibility): .failed(.needsAccessibility)
        case .refused(let reason), .failed(let reason): .failed(.clickRefused(reason))
        }
    }
}
