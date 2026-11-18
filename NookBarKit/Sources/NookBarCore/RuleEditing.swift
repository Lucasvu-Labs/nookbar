import Foundation

/// Why a command cannot be approved (RULE-11, ADR-FURL-2026-10-22-006).
public enum CommandProblem: String, Error, Equatable, Sendable {
    case empty
    /// More than `CommandText.longest` characters.
    case tooLong
    /// A control, format, line or paragraph separator, private-use, surrogate or unassigned character, which could hide
    /// what the command does.
    case hiddenCharacters
}

/// The text of a shell command as NookBar approves it (RULE-11, ADR-FURL-2026-10-22-005, ADR-FURL-2026-10-22-006).
public enum CommandText {
    public static let longest = 2000
    /// What NookBar signs before the command, so that an approval of the same text for another use never verifies.
    public static let approvalContext = "com.lucasvu-labs.nookbar.script-rule.v1"
    /// What NookBar signs before an AppleScript rule's target and script (RULE-14, ADR-FURL-2026-11-10-004).
    public static let appleScriptContext = "com.lucasvu-labs.nookbar.applescript-rule.v1"

    /// Why `command` cannot be approved, or nil when it can: 1 to 2,000 characters, none of them hidden.
    public static func problem(in command: String) -> CommandProblem? {
        if command.isEmpty {
            return .empty
        }
        if command.count > longest {
            return .tooLong
        }
        let hidden: [Unicode.GeneralCategory] = [
            .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned,
        ]
        if command.unicodeScalars.contains(where: { hidden.contains($0.properties.generalCategory) }) {
            return .hiddenCharacters
        }
        return nil
    }

    /// The bytes an approval signs: the context, a line feed and the command, in UTF-8.
    public static func signedMessage(_ command: String) -> Data {
        Data("\(approvalContext)\n\(command)".utf8)
    }
}

/// What an approval covers (RULE-11, RULE-14, ADR-FURL-2026-11-10-004): a shell command, or one line of AppleScript
/// with the app it names. Each signs a context of its own, so that an approval of one never verifies as the other.
public enum ApprovedText: Equatable, Sendable {
    case shell(String)
    case appleScript(String, target: String)

    /// The text the user reads before approving: the command, or the script.
    public var text: String {
        switch self {
        case .shell(let command): command
        case .appleScript(let script, _): script
        }
    }

    public var isScript: Bool {
        if case .appleScript = self {
            return true
        }
        return false
    }

    /// The bytes an approval signs.
    public var signedMessage: Data {
        switch self {
        case .shell(let command): CommandText.signedMessage(command)
        case .appleScript(let script, let target):
            Data("\(CommandText.appleScriptContext)\n\(target)\n\(script)".utf8)
        }
    }
}

extension RuleTrigger {
    /// What an approval of this trigger covers: a shell command, or an AppleScript with its target; nil for a trigger
    /// that runs nothing the user approves (RULE-11, RULE-14).
    public var approvedText: ApprovedText? {
        switch self {
        case .shellCommand(let check): .shell(check.command)
        case .appleScript(let check): .appleScript(check.script, target: check.target)
        default: nil
        }
    }

    /// The approval the trigger holds, if it runs approved text.
    public var approval: Data? {
        switch self {
        case .shellCommand(let check): check.approval
        case .appleScript(let check): check.approval
        default: nil
        }
    }

    /// This trigger holding `approval`; a trigger that runs no approved text stays as it is.
    public func holding(_ approval: Data?) -> RuleTrigger {
        switch self {
        case .shellCommand(var check):
            check.approval = approval
            return .shellCommand(check)
        case .appleScript(var check):
            check.approval = approval
            return .appleScript(check)
        default:
            return self
        }
    }
}

/// Why the rule editor refuses a rule (R1 of slice 9).
public enum RuleEditError: Error, Equatable, Sendable {
    case name(ProfileNameProblem)
    case missingApp
    /// No network name, or one longer than 32 bytes, the most a Wi-Fi network's name holds.
    case invalidNetwork
    /// No text for the device, and not Any device.
    case missingDevice
    case missingDisplay
    case sameStartAndEnd
    case command(CommandProblem)
    /// An AppleScript rule's script cannot be approved (RULE-14).
    case script(CommandProblem)
    case missingProfile
    case missingItem
    /// 200 rules already.
    case limitReached
}

/// The rule editor's checks (R1 of slice 9): what it saves is `checked`'s rule, its name without white space at both
/// ends and every value inside `RuleLimits`.
public enum RuleEditCheck {
    public static let longestNetworkName = 32
    public static let longestBundleIdentifier = 255

    /// Whether `text` is a bundle identifier an AppleScript rule may name (RULE-14): 1 to 255 ASCII letters, digits,
    /// dots and hyphens, starting with a letter or a digit, so that `osascript` never reads it as an option.
    public static func isBundleIdentifier(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first, text.unicodeScalars.count <= longestBundleIdentifier else {
            return false
        }
        func allowed(_ scalar: Unicode.Scalar) -> Bool {
            scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
        }
        return allowed(first) && text.unicodeScalars.allSatisfy { allowed($0) || $0 == "." || $0 == "-" }
    }

    /// The rule as Save keeps it, or why it is refused. `profiles` are the IDs of the profiles that exist.
    public static func checked(_ rule: Rule, profiles: Set<UUID>) -> Result<Rule, RuleEditError> {
        var result = rule
        switch ProfileRules.name(rule.name) {
        case .failure(let problem): return .failure(.name(problem))
        case .success(let name): result.name = name
        }
        switch rule.trigger {
        case .appLaunched(let bundle), .appQuit(let bundle), .appActivated(let bundle):
            let trimmed = bundle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure(.missingApp) }
            result.trigger =
                switch rule.trigger {
                case .appLaunched: .appLaunched(bundleIdentifier: trimmed)
                case .appQuit: .appQuit(bundleIdentifier: trimmed)
                default: .appActivated(bundleIdentifier: trimmed)
                }
        case .wifiJoined(let name), .wifiNotMatching(let name):
            guard !name.isEmpty, name.utf8.count <= longestNetworkName else { return .failure(.invalidNetwork) }
        case .bluetoothConnected(let part), .bluetoothDisconnected(let part):
            if let part, part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failure(.missingDevice)
            }
        case .displayConnected(let display, _):
            guard display != .unset else { return .failure(.missingDisplay) }
        case .timeWindow(let window):
            guard !window.isEmpty else { return .failure(.sameStartAndEnd) }
        case .shellCommand(let check):
            if let problem = CommandText.problem(in: check.command) {
                return .failure(.command(problem))
            }
        case .appleScript(var check):
            let target = check.target.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isBundleIdentifier(target) else { return .failure(.missingApp) }
            if let problem = CommandText.problem(in: check.script) {
                return .failure(.script(problem))
            }
            check.target = target
            result.trigger = .appleScript(check)
        case .batteryBelow, .powerAdapter, .iconChanged, .wifiDisconnected, .systemAppearance:
            break
        }
        if case .switchProfile(let id) = rule.action, !profiles.contains(id) {
            return .failure(.missingProfile)
        }
        return .success(result.clamped())
    }
}
