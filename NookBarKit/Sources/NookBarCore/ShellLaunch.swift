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
