import Foundation
import NookBarCore
import Observation

/// The rule editor's fields (R1 of slice 9, SPEC-FURL-2026-11-18-003 R3): one rule's name, its event, whether it
/// reverts when its condition ends, and its action, built into a `Rule` on Save.
@Observable
public final class RuleEditor {
    public enum TriggerKind: String, CaseIterable, Sendable {
        case appLaunched
        case appQuit
        case appActivated
        case battery
        case adapter
        case wifi
        case wifiDisconnected
        case wifiNotMatching
        case bluetooth
        case bluetoothDisconnected
        case displayConnected
        case systemAppearance
        case timeWindow
        case shell
        case icon
        case appleScript
    }

    public enum ActionKind: String, CaseIterable, Sendable {
        case showHidden, showAlwaysHidden, showItem, switchProfile
    }

    public let id: UUID
    public let isNew: Bool
    public let isEnabled: Bool
    public var name: String
    public var revertsWhenEnded: Bool
    public var triggerKind: TriggerKind
    public var bundleIdentifier: String
    public var batteryPercent: Int
    public var adapterConnected: Bool
    public var networkName: String
    public var anyDevice: Bool
    public var deviceText: String
    public var selectedDisplay: DisplayKey?
    public var selectedDisplayName: String?
    public var darkAppearance: Bool
    public var startMinute: Int
    public var endMinute: Int
    /// Calendar weekdays, 1 (Sunday) to 7; empty is every day.
    public var weekdays: Set<Int>
    public var command: String
    /// An AppleScript rule's one line, and the bundle identifier of the app it talks to (RULE-14).
    public var script = ""
    public var scriptTarget = ""
    public var intervalMinutes: Int
    public var actionKind: ActionKind
    public var seconds: Int
    /// A time window's show lasts until the window ends (R6.b).
    public var untilWindowEnds: Bool
    public var item: ItemKey?
    public var profile: UUID?
    /// The item an icon-changed rule watches, and how often it is checked (RULE-08, R2 of slice 14).
    public var iconItem: ItemKey?
    public var iconIntervalSeconds: Int = 60

    public var supportsRevert: Bool {
        trigger.supportsRevert
    }

    /// Sets the target app's bundle identifier and pre-fills empty new-rule names with the app's name (`R3.a`).
    public func selectApplication(name appName: String, bundle: String, forScript: Bool = false) {
        let trimmedBundle = bundle.trimmingCharacters(in: .whitespacesAndNewlines)
        if forScript {
            scriptTarget = trimmedBundle
        } else {
            bundleIdentifier = trimmedBundle
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAppName = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNew, trimmedName.isEmpty, !cleanAppName.isEmpty {
            name = cleanAppName
        }
    }

    /// Whether the command, or an AppleScript rule's script, differs from the one the rule had, so the user typed it:
    /// Save approves only such text.
    public var commandTyped: Bool {
        switch triggerKind {
        case .appleScript: script != originalScript
        default: command != originalCommand
        }
    }

    @ObservationIgnored private let originalCommand: String
    @ObservationIgnored private let originalApproval: Data?
    @ObservationIgnored private let originalScript: String
    @ObservationIgnored private let originalTarget: String

    /// The editor for `rule`, or for a new rule.
    public init(rule: Rule? = nil, newID: UUID = UUID()) {
        id = rule?.id ?? newID
        isNew = rule == nil
        isEnabled = rule?.isEnabled ?? true
        name = rule?.name ?? ""
        revertsWhenEnded = rule?.revertsWhenEnded ?? false
        triggerKind = .appActivated
        bundleIdentifier = ""
        batteryPercent = 20
        adapterConnected = true
        networkName = ""
        anyDevice = false
        deviceText = ""
        selectedDisplay = nil
        selectedDisplayName = nil
        darkAppearance = true
        startMinute = 9 * 60
        endMinute = 17 * 60
        weekdays = []
        intervalMinutes = 5
        actionKind = .showHidden
        seconds = RuleLimits.defaultShowSeconds
        untilWindowEnds = false
        var command = ""
        var approval: Data?
        var script = ""
        var target = ""
        switch rule?.trigger {
        case .appLaunched(let bundle):
            triggerKind = .appLaunched
            bundleIdentifier = bundle
        case .appQuit(let bundle):
            triggerKind = .appQuit
            bundleIdentifier = bundle
        case .appActivated(let bundle):
            triggerKind = .appActivated
            bundleIdentifier = bundle
        case .batteryBelow(let percent):
            triggerKind = .battery
            batteryPercent = percent
        case .powerAdapter(let connected):
            triggerKind = .adapter
            adapterConnected = connected
        case .wifiJoined(let network):
            triggerKind = .wifi
            networkName = network
        case .wifiDisconnected:
            triggerKind = .wifiDisconnected
        case .wifiNotMatching(let network):
            triggerKind = .wifiNotMatching
            networkName = network
        case .bluetoothConnected(let part):
            triggerKind = .bluetooth
            anyDevice = part == nil
            deviceText = part ?? ""
        case .bluetoothDisconnected(let part):
            triggerKind = .bluetoothDisconnected
            anyDevice = part == nil
            deviceText = part ?? ""
        case .displayConnected(let display, let displayName):
            triggerKind = .displayConnected
            selectedDisplay = display
            selectedDisplayName = displayName
        case .systemAppearance(let dark):
            triggerKind = .systemAppearance
            darkAppearance = dark
        case .timeWindow(let window):
            triggerKind = .timeWindow
            startMinute = window.startMinute
            endMinute = window.endMinute
            weekdays = window.weekdays
        case .shellCommand(let check):
            triggerKind = .shell
            command = check.command
            approval = check.approval
            intervalMinutes = max(1, check.intervalSeconds / 60)
        case .iconChanged(let watched, let interval):
            triggerKind = .icon
            iconItem = watched
            iconIntervalSeconds = interval
        case .appleScript(let check):
            triggerKind = .appleScript
            script = check.script
            target = check.target
            approval = check.approval
            intervalMinutes = max(1, check.intervalSeconds / 60)
        case nil:
            break
        }
        self.command = command
        originalCommand = command
        originalApproval = approval
        self.script = script
        scriptTarget = target
        originalScript = script
        originalTarget = target
        switch rule?.action {
        case .showZone(let zone, let seconds):
            actionKind = zone == .alwaysHidden ? .showAlwaysHidden : .showHidden
            self.seconds = seconds ?? RuleLimits.defaultShowSeconds
            untilWindowEnds = seconds == nil
        case .showItem(let key, let seconds):
            actionKind = .showItem
            item = key
            self.seconds = seconds ?? RuleLimits.defaultShowSeconds
            untilWindowEnds = seconds == nil
        case .switchProfile(let id):
            actionKind = .switchProfile
            profile = id
        case nil:
            break
        }
    }

    /// The event as the fields give it now, for the permission it needs while it is edited (PERM-05).
    public var trigger: RuleTrigger {
        switch triggerKind {
        case .appLaunched: .appLaunched(bundleIdentifier: bundleIdentifier)
        case .appQuit: .appQuit(bundleIdentifier: bundleIdentifier)
        case .appActivated: .appActivated(bundleIdentifier: bundleIdentifier)
        case .battery: .batteryBelow(percent: batteryPercent)
        case .adapter: .powerAdapter(connected: adapterConnected)
        case .wifi: .wifiJoined(networkName: networkName)
        case .wifiDisconnected: .wifiDisconnected
        case .wifiNotMatching: .wifiNotMatching(networkName: networkName)
        case .bluetooth: .bluetoothConnected(nameContains: anyDevice ? nil : deviceText)
        case .bluetoothDisconnected: .bluetoothDisconnected(nameContains: anyDevice ? nil : deviceText)
        case .displayConnected:
            .displayConnected(display: selectedDisplay ?? .unset, name: selectedDisplayName)
        case .systemAppearance:
            .systemAppearance(dark: darkAppearance)
        case .timeWindow: .timeWindow(TimeWindow(startMinute: startMinute, endMinute: endMinute, weekdays: weekdays))
        case .icon:
            .iconChanged(item: iconItem ?? Self.noItem, intervalSeconds: iconIntervalSeconds)
        case .appleScript:
            .appleScript(
                AppleScriptCheck(
                    target: scriptTarget, script: script, intervalSeconds: intervalMinutes * 60,
                    approval: script == originalScript && scriptTarget == originalTarget ? originalApproval : nil))
        case .shell:
            .shellCommand(
                ShellCheck(
                    command: command, intervalSeconds: intervalMinutes * 60,
                    approval: command == originalCommand ? originalApproval : nil))
        }
    }

    /// The item an icon rule shows while none is chosen; `build()` never saves it.
    static let noItem: ItemKey = {
        guard let key = ItemKey(text: "com.lucasvu-labs.nookbar/no item") else {
            preconditionFailure("not an item key")
        }
        return key
    }()

    /// The rule the fields describe, or what is missing that the controller's checks cannot see.
    public func build() -> Result<Rule, RuleEditError> {
        if triggerKind == .icon, iconItem == nil {
            return .failure(.missingItem)
        }
        if triggerKind == .displayConnected, selectedDisplay == nil || selectedDisplay == .unset {
            return .failure(.missingDisplay)
        }
        let length: Int? = triggerKind == .timeWindow && untilWindowEnds ? nil : seconds
        let action: RuleAction
        switch actionKind {
        case .showHidden: action = .showZone(.hidden, seconds: length)
        case .showAlwaysHidden: action = .showZone(.alwaysHidden, seconds: length)
        case .showItem:
            guard let item else { return .failure(.missingItem) }
            action = .showItem(item, seconds: length)
        case .switchProfile:
            guard let profile else { return .failure(.missingProfile) }
            action = .switchProfile(profile)
        }
        return .success(
            Rule(
                id: id, name: name, isEnabled: isEnabled,
                revertsWhenEnded: supportsRevert && revertsWhenEnded,
                trigger: trigger, action: action))
    }
}
