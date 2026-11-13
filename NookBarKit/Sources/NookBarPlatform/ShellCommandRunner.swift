import Darwin
import Foundation
import NookBarCore
import Synchronization

/// Starts and watches a process (R5 of slice 9). `PosixSpawner` is macOS's; tests give one that starts nothing.
public protocol ProcessSpawning: Sendable {
    /// Starts `launch` as the leader of a process group of its own; its process ID, or throws `POSIXError`.
    func spawn(_ launch: ShellLaunch) throws -> Int32
    /// The wait status of `pid` once it has ended, or nil when `limit` passes first, leaving it unreaped. It may be
    /// asked again.
    func waitForExit(_ pid: Int32, within limit: Duration) async -> Int32?
    /// Sends `signal` to the process group `pid` leads.
    func signalGroup(_ pid: Int32, _ signal: Int32)
    /// Reaps `pid` once its group has been killed; one that has not ended yet is reaped as it ends.
    func reap(_ pid: Int32)
}

extension UserAccount {
    /// The user NookBar runs as, from the user database, never from `HOME` or `USER` (ADR-FURL-2026-10-22-006).
    public static func current() -> UserAccount {
        guard let entry = getpwuid(getuid()) else { return UserAccount(name: NSUserName(), home: "/") }
        return UserAccount(name: String(cString: entry.pointee.pw_name), home: String(cString: entry.pointee.pw_dir))
    }
}

/// Runs approved commands and AppleScript rules' checks (RULE-12, RULE-14, R5 of slice 9, ADR-FURL-2026-11-10-004):
/// `ShellLaunch.plan` through the spawner, true only for exit 0. A
/// command still running after 10 s gets SIGTERM for its whole group, and SIGKILL 1 s later; once its leader ends, what
/// is left of the group gets SIGKILL, so that no child outlives the check. `stopAll` kills every group still running
/// and starts no more, as NookBar quits.
public final class ShellCommandRunner: ShellCommandRunning {
    private struct State {
        var running: Set<Int32> = []
        var stopped = false
    }

    private let spawner: any ProcessSpawning
    private let account: @Sendable () -> UserAccount
    private let state = Mutex(State())

    public init(
        spawner: any ProcessSpawning = PosixSpawner(),
        account: @escaping @Sendable () -> UserAccount = UserAccount.current
    ) {
        self.spawner = spawner
        self.account = account
    }

    public func run(_ command: String) async -> ShellOutcome {
        await run(launch: ShellLaunch.plan(command: command, account: account()))
    }

    public func runAppleScript(_ script: String, target: String) async -> ShellOutcome {
        await run(launch: ShellLaunch.plan(appleScript: script, target: target, account: account()))
    }

    /// Starts `launch`, waits up to 10 s, then ends its group: the one path every rule's process takes.
    private func run(launch: ShellLaunch) async -> ShellOutcome {
        let started: Result<Int32, POSIXError> = state.withLock { state in
            guard !state.stopped else { return .failure(POSIXError(.ECANCELED)) }
            do {
                let pid = try spawner.spawn(launch)
                state.running.insert(pid)
                return .success(pid)
            } catch let error as POSIXError {
                return .failure(error)
            } catch {
                return .failure(POSIXError(.EIO))
            }
        }
        let pid: Int32
        switch started {
        case .failure(let error): return .notStarted(error.code.rawValue)
        case .success(let started): pid = started
        }
        defer { _ = state.withLock { $0.running.remove(pid) } }
        // The leader stays a zombie until `reap`, so its group's ID cannot go to another process before the group's
        // last kill (review F7).
        if let status = await spawner.waitForExit(pid, within: ShellLaunch.timeLimit) {
            spawner.signalGroup(pid, SIGKILL)
            spawner.reap(pid)
            return ShellOutcome.of(waitStatus: status)
        }
        spawner.signalGroup(pid, SIGTERM)
        if await spawner.waitForExit(pid, within: ShellLaunch.killGrace) == nil {
            spawner.signalGroup(pid, SIGKILL)
            _ = await spawner.waitForExit(pid, within: .seconds(5))
        }
        spawner.signalGroup(pid, SIGKILL)
        spawner.reap(pid)
        return .timedOut
    }

    public func stopAll() {
        let running = state.withLock { state in
            state.stopped = true
            return state.running
        }
        for pid in running {
            spawner.signalGroup(pid, SIGKILL)
        }
    }
}

/// macOS's `posix_spawn` with the attributes of R5: a process group of its own, every signal at its default (NookBar
/// ignores SIGTERM, SIGHUP and SIGINT to quit through dispatch sources, and a child would inherit that), none blocked,
/// no descriptor of NookBar's but standard input and output on `/dev/null`, in the launch's folder. A thread per
/// process waits for its end, and `reap` collects it then or at once, so that no zombie is left however it ends.
public struct PosixSpawner: ProcessSpawning {
    public struct StandardFile: Equatable, Sendable {
        public var descriptor: Int32
        public var path: String
        public var flags: Int32

        public init(descriptor: Int32, path: String, flags: Int32) {
            self.descriptor = descriptor
            self.path = path
            self.flags = flags
        }
    }

    public struct Attributes: Equatable, Sendable {
        public var flags: Int32
        public var defaultSignals: Set<Int32>
        public var blockedSignals: Set<Int32>
        public var standardFiles: [StandardFile]
    }

    public static let attributes = Attributes(
        flags: Int32(
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT),
        // Every signal but the two that cannot be caught or ignored anyway.
        defaultSignals: Set((1..<NSIG).filter { $0 != SIGKILL && $0 != SIGSTOP }),
        blockedSignals: [],
        standardFiles: [
            StandardFile(descriptor: 0, path: "/dev/null", flags: O_RDONLY),
            StandardFile(descriptor: 1, path: "/dev/null", flags: O_WRONLY),
            StandardFile(descriptor: 2, path: "/dev/null", flags: O_WRONLY),
        ])

    private let watches = ExitWatches()

    public init() {}

    public func spawn(_ launch: ShellLaunch) throws -> Int32 {
        let attributes = Self.attributes
        var spawnAttributes: posix_spawnattr_t?
        try check(posix_spawnattr_init(&spawnAttributes))
        defer { posix_spawnattr_destroy(&spawnAttributes) }
        try check(posix_spawnattr_setflags(&spawnAttributes, Int16(attributes.flags)))
        try check(posix_spawnattr_setpgroup(&spawnAttributes, 0))
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in attributes.defaultSignals {
            sigaddset(&defaults, signal)
        }
        try check(posix_spawnattr_setsigdefault(&spawnAttributes, &defaults))
        var mask = sigset_t()
        sigemptyset(&mask)
        try check(posix_spawnattr_setsigmask(&spawnAttributes, &mask))

        var actions: posix_spawn_file_actions_t?
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        for file in attributes.standardFiles {
            try check(posix_spawn_file_actions_addopen(&actions, file.descriptor, file.path, file.flags, 0))
        }
        try check(posix_spawn_file_actions_addchdir(&actions, launch.directory))

        let arguments = launch.arguments.map { strdup($0) } + [nil]
        let environment = launch.environment.sorted { $0.key < $1.key }.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            for pointer in arguments + environment {
                free(pointer)
            }
        }
        var pid: pid_t = 0
        try check(posix_spawn(&pid, launch.executable, &actions, &spawnAttributes, arguments, environment))
        watches.watch(pid)
        return pid
    }

    public func waitForExit(_ pid: Int32, within limit: Duration) async -> Int32? {
        await watches.wait(for: pid, within: limit)
    }

    public func reap(_ pid: Int32) {
        watches.reap(pid)
    }

    public func signalGroup(_ pid: Int32, _ signal: Int32) {
        // The group may be gone already: ESRCH is no error here.
        _ = killpg(pid, signal)
    }

    private func check(_ result: Int32) throws {
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO) }
    }
}

/// One waiting thread per spawned process, which waits for its end without reaping it, so that the process stays a
/// zombie and its group's ID stays its own until `reap`, and wakes whoever waits for it.
final class ExitWatches: Sendable {
    private struct Watch {
        var status: Int32?
        var waiters: [UUID: CheckedContinuation<Int32?, Never>] = [:]
        /// `reap` came before the process ended, as for one stuck after SIGKILL: `finish` reaps it (review F9).
        var reapWhenEnded = false
    }

    private let watches = Mutex<[Int32: Watch]>([:])
    /// Reaps a process that has ended, as `waitpid` with `WNOHANG` does: its ID, 0 while it runs, -1 when there is none.
    private let collect: @Sendable (Int32) -> Int32

    init(
        collect: @escaping @Sendable (Int32) -> Int32 = { pid in
            var status: Int32 = 0
            return waitpid(pid, &status, WNOHANG)
        }
    ) {
        self.collect = collect
    }

    /// How many processes are still watched.
    var watched: Int { watches.withLock { $0.count } }

    func watch(_ pid: Int32) {
        track(pid)
        let thread = Thread { [self] in
            var info = siginfo_t()
            var result: Int32
            repeat {
                result = waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT)
            } while result == -1 && errno == EINTR
            finish(pid, status: result == 0 ? Self.waitStatus(info) : -1)
        }
        thread.name = "NookBar shell check"
        thread.start()
    }

    /// Starts watching `pid` without a thread of its own; `watch` adds the thread that calls `finish`.
    func track(_ pid: Int32) {
        watches.withLock { $0[pid] = Watch() }
    }

    func wait(for pid: Int32, within limit: Duration) async -> Int32? {
        let id = UUID()
        return await withCheckedContinuation { continuation in
            let done = watches.withLock { watches -> Int32?? in
                guard var watch = watches[pid] else { return .some(-1) }
                if let status = watch.status {
                    // Delivered: nobody waits for it again; `reap` follows once its group is killed.
                    watches[pid] = nil
                    return .some(status)
                }
                watch.waiters[id] = continuation
                watches[pid] = watch
                return .none
            }
            if let done {
                continuation.resume(returning: done)
                return
            }
            let (seconds, attoseconds) = limit.components
            let delay = Double(seconds) + Double(attoseconds) / 1e18
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
                let late = watches.withLock { watches in watches[pid]?.waiters.removeValue(forKey: id) }
                late?.resume(returning: nil)
            }
        }
    }

    /// Reaps `pid` once its group is killed; one that has not ended yet is reaped as it ends (review F9).
    func reap(_ pid: Int32) {
        guard collect(pid) == 0 else {
            // Reaped, or no process left to reap.
            watches.withLock { $0[pid] = nil }
            return
        }
        let endedMeanwhile = watches.withLock { watches -> Bool in
            guard var watch = watches[pid], watch.status == nil else {
                // Its thread saw it end after the look above.
                watches[pid] = nil
                return true
            }
            watch.reapWhenEnded = true
            watches[pid] = watch
            return false
        }
        if endedMeanwhile {
            _ = collect(pid)
        }
    }

    /// The wait status `waitpid` would give for the end `info` describes.
    private static func waitStatus(_ info: siginfo_t) -> Int32 {
        switch info.si_code {
        case CLD_EXITED: (info.si_status & 0xff) << 8
        default: info.si_status & 0x7f
        }
    }

    /// `pid` ended with `status`: its waiting thread saw it.
    func finish(_ pid: Int32, status: Int32) {
        let (waiters, reapNow) = watches.withLock { watches -> ([CheckedContinuation<Int32?, Never>], Bool) in
            guard var watch = watches[pid] else { return ([], false) }
            let waiting = Array(watch.waiters.values)
            if watch.reapWhenEnded {
                watches[pid] = nil
                return (waiting, true)
            }
            if waiting.isEmpty {
                // Kept for the next wait, which takes it.
                watch.status = status
                watches[pid] = watch
            } else {
                watches[pid] = nil
            }
            return (waiting, false)
        }
        if reapNow {
            _ = collect(pid)
        }
        for waiter in waiters {
            waiter.resume(returning: status)
        }
    }
}
