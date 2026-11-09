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

/// Why the rule editor refuses a rule (R1 of slice 9).
public enum RuleEditError: Error, Equatable, Sendable {
    case name(ProfileNameProblem)
    case missingApp
    /// No network name, or one longer than 32 bytes, the most a Wi-Fi network's name holds.
    case invalidNetwork
    /// No text for the device, and not Any device.
    case missingDevice
    case sameStartAndEnd
    case command(CommandProblem)
    case missingProfile
    case missingItem
    /// 200 rules already.
    case limitReached
}

/// The rule editor's checks (R1 of slice 9): what it saves is `checked`'s rule, its name without white space at both
/// ends and every value inside `RuleLimits`.
public enum RuleEditCheck {
    public static let longestNetworkName = 32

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
        case .wifiJoined(let name):
            guard !name.isEmpty, name.utf8.count <= longestNetworkName else { return .failure(.invalidNetwork) }
        case .bluetoothConnected(let part):
            if let part, part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .failure(.missingDevice)
            }
        case .timeWindow(let window):
            guard !window.isEmpty else { return .failure(.sameStartAndEnd) }
        case .shellCommand(let check):
            if let problem = CommandText.problem(in: check.command) {
                return .failure(.command(problem))
            }
        case .batteryBelow, .powerAdapter, .iconChanged:
            break
        }
        if case .switchProfile(let id) = rule.action, !profiles.contains(id) {
            return .failure(.missingProfile)
        }
        return .success(result.clamped())
    }
}
