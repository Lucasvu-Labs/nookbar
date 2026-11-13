import Foundation

/// The user NookBar runs as, from the user database rather than the environment (RULE-12, ADR-FURL-2026-10-22-006).
public struct UserAccount: Equatable, Sendable {
    public var name: String
    public var home: String

    public init(name: String, home: String) {
        self.name = name
        self.home = home
    }
}

/// How NookBar starts an approved command (RULE-12, R5 of slice 9): `/bin/zsh -f -c`, which reads no startup file but
/// the root-owned `/etc/zshenv`, with an environment it sets and does not inherit, in the user's home folder.
public struct ShellLaunch: Equatable, Sendable {
    public static let shell = "/bin/zsh"
    public static let path = "/usr/bin:/bin:/usr/sbin:/sbin"
    public static let language = "en_US.UTF-8"
    /// How long a check may run before its process group gets SIGTERM.
    public static let timeLimit: Duration = .seconds(10)
    /// How long after SIGTERM the group gets SIGKILL.
    public static let killGrace: Duration = .seconds(1)

    public var executable: String
    /// The whole argument vector, the program's name first.
    public var arguments: [String]
    public var environment: [String: String]
    public var directory: String

    public init(executable: String, arguments: [String], environment: [String: String], directory: String) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
    }

    /// The one program an AppleScript rule's check runs (RULE-14, ADR-FURL-2026-11-10-004).
    public static let osascript = "/usr/bin/osascript"
    /// The name the shell gives `$0` in an AppleScript rule's check.
    public static let appleScriptName = "nookbar-applescript"
    /// The wrapper every AppleScript rule's script runs in, one line per `-e`, none with a single quote
    /// (ADR-FURL-2026-11-10-004). It stops with -600 when the target app is not running, so a check never opens it; runs
    /// the script; and fails when the result is false, a non-zero integer or nothing at all, so that only exit 0 is
    /// true.
    public static let appleScriptWrapper = [
        "on run argv",
        "if running of application id (item 1 of argv) is false then error number -600",
        "set nookbarResult to run script (item 2 of argv)",
        "if nookbarResult is false then error number 1",
        "if class of nookbarResult is integer and nookbarResult is not 0 then error number 1",
        "end run",
    ]

    /// The shell's command string for an AppleScript rule's check: NookBar's fixed text, with the target and the script
    /// after it as `$1` and `$2`, never inside it (INV3 of SPEC-FURL-2026-11-10-006).
    public static var appleScriptCommand: String {
        let lines = appleScriptWrapper.map { "-e '\($0)'" }.joined(separator: " ")
        return "exec \(osascript) \(lines) \"$1\" \"$2\""
    }

    /// The launch of an AppleScript rule's check of `script` for the app `target`, for `account`: `zsh -f -c` with the
    /// fixed command string and environment, the target and the script as its positional parameters.
    public static func plan(appleScript script: String, target: String, account: UserAccount) -> ShellLaunch {
        var launch = plan(command: appleScriptCommand, account: account)
        launch.arguments += [appleScriptName, target, script]
        return launch
    }

    /// The launch of `command` for `account`; nothing of NookBar's own environment comes into it.
    public static func plan(command: String, account: UserAccount) -> ShellLaunch {
        ShellLaunch(
            executable: shell, arguments: [shell, "-f", "-c", command],
            environment: [
                "PATH": path, "HOME": account.home, "USER": account.name, "LOGNAME": account.name, "LANG": language,
            ],
            directory: account.home)
    }
}

/// What became of one AppleScript rule's check (RULE-14): the script ran with a shell outcome, or Automation's answer
/// kept it from running. Only a run that succeeded counts as true.
public enum AppleScriptOutcome: Equatable, Sendable {
    case ran(ShellOutcome)
    case skipped(AutomationState)

    public var isTrue: Bool {
        self == .ran(.succeeded)
    }

    /// The outcome as the log names it: never the script or the target.
    public var logName: String {
        switch self {
        case .ran(let outcome): outcome.logName
        case .skipped(let answer): "not run, automation \(answer.logName)"
        }
    }
}

/// What became of one check (RULE-07, RULE-12): only `succeeded` counts as true.
public enum ShellOutcome: Equatable, Sendable {
    case succeeded
    /// Exited with a status other than 0.
    case failed(Int32)
    /// Ended by a signal it did not handle.
    case signalled(Int32)
    /// Still running when the time limit passed.
    case timedOut
    /// The process could not start: the POSIX error number.
    case notStarted(Int32)

    public var isTrue: Bool {
        self == .succeeded
    }

    /// The outcome as the log names it: never the command.
    public var logName: String {
        switch self {
        case .succeeded: "exit 0"
        case .failed(let status): "exit \(status)"
        case .signalled(let signal): "signal \(signal)"
        case .timedOut: "timed out"
        case .notStarted(let code): "not started, errno \(code)"
        }
    }

    /// The outcome of a process whose wait status, as the system reports it, is `status`.
    public static func of(waitStatus status: Int32) -> ShellOutcome {
        // The macros of <sys/wait.h>: the low seven bits hold the signal, 0 when the process exited.
        let signal = status & 0x7f
        if signal == 0 {
            let code = (status >> 8) & 0xff
            return code == 0 ? .succeeded : .failed(code)
        }
        return .signalled(signal)
    }
}
