import Darwin
import Foundation
import NookBarCore
import NookBarPlatform
import Synchronization
import Testing

/// A process spawner that starts nothing: each spawn gets a process ID, and how that process behaves is scripted. The
/// session's safety rule allows no real process in a test of the rules' runner (Q14 of slice 9).
final class FakeSpawner: ProcessSpawning {
    enum Behavior: Sendable {
        /// Exits with this wait status at once.
        case exits(Int32)
        /// Never exits on its own; SIGTERM ends it with that signal's status.
        case hangs
        /// Ignores SIGTERM; only SIGKILL ends it.
        case ignoresTerm
        /// The spawn fails with this POSIX error.
        case failsToStart(Int32)
        /// Its first wait lasts until a signal ends it, whatever the limit.
        case blocks
    }

    struct State {
        var behaviors: [Behavior]
        var launches: [ShellLaunch] = []
        var signals: [(pid: Int32, signal: Int32)] = []
        /// Each signal and reap in order, as "TERM", "KILL" or "reap".
        var steps: [String] = []
        var waits: [Duration] = []
        var exited: [Int32: Int32] = [:]
        var running: [Int32: Behavior] = [:]
        var parked: [Int32: CheckedContinuation<Int32?, Never>] = [:]
        var nextPID: Int32 = 100
    }

    let state: Mutex<State>

    init(_ behaviors: [Behavior]) {
        state = Mutex(State(behaviors: behaviors))
    }

    func spawn(_ launch: ShellLaunch) throws -> Int32 {
        try state.withLock { state in
            state.launches.append(launch)
            let behavior = state.behaviors.isEmpty ? .exits(0) : state.behaviors.removeFirst()
            if case .failsToStart(let code) = behavior {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            state.nextPID += 1
            let pid = state.nextPID
            if case .exits(let status) = behavior {
                state.exited[pid] = status
            } else {
                state.running[pid] = behavior
            }
            return pid
        }
    }

    func waitForExit(_ pid: Int32, within limit: Duration) async -> Int32? {
        let blocks = state.withLock { state -> Bool in
            state.waits.append(limit)
            if case .blocks = state.running[pid] {
                return state.exited[pid] == nil
            }
            return false
        }
        guard blocks else { return state.withLock { $0.exited[pid] } }
        return await withCheckedContinuation { continuation in
            let done = state.withLock { state -> Int32? in
                if let status = state.exited[pid] {
                    return status
                }
                state.parked[pid] = continuation
                return nil
            }
            if let done {
                continuation.resume(returning: done)
            }
        }
    }

    func signalGroup(_ pid: Int32, _ signal: Int32) {
        let parked = state.withLock { state -> CheckedContinuation<Int32?, Never>? in
            state.signals.append((pid, signal))
            state.steps.append(signal == SIGKILL ? "KILL" : signal == SIGTERM ? "TERM" : "\(signal)")
            guard let behavior = state.running[pid] else { return nil }
            switch (behavior, signal) {
            case (.hangs, SIGTERM), (.blocks, _), (_, SIGKILL):
                state.running[pid] = nil
                state.exited[pid] = signal
                return state.parked.removeValue(forKey: pid)
            default:
                return nil
            }
        }
        parked?.resume(returning: signal)
    }

    func reap(_ pid: Int32) {
        state.withLock { $0.steps.append("reap") }
    }

    var signals: [Int32] { state.withLock { $0.signals.map(\.signal) } }
    var steps: [String] { state.withLock(\.steps) }
    var waits: [Duration] { state.withLock(\.waits) }
    var launches: [ShellLaunch] { state.withLock(\.launches) }
}

/// How NookBar runs an approved command and ends it (R5 of slice 9, RULE-12).
@Suite("Shell command runner")
struct ShellCommandRunnerTests {
    let account = UserAccount(name: "anh", home: "/Users/anh")

    func runner(_ spawner: FakeSpawner) -> ShellCommandRunner {
        ShellCommandRunner(spawner: spawner, account: { [account] in account })
    }

    @Test("a command that exits 0 is true; the group is killed after it so no child outlives the check (R5.a)")
    func success() async {
        let spawner = FakeSpawner([.exits(0)])
        #expect(await runner(spawner).run("test -d \"$HOME\"") == .succeeded)
        #expect(spawner.launches == [ShellLaunch.plan(command: "test -d \"$HOME\"", account: account)])
        #expect(spawner.signals == [SIGKILL])
        #expect(spawner.waits == [.seconds(10)])
    }

    @Test(
        "an AppleScript check runs its own launch on the same path: exit 0 is true and the group is killed after it (R2.a of SPEC-FURL-2026-11-10-006)"
    )
    func appleScript() async {
        let script = #"tell application "Music" to player state is playing"#
        let spawner = FakeSpawner([.exits(0), .exits(1 << 8)])
        let runner = runner(spawner)
        #expect(await runner.runAppleScript(script, target: "com.apple.Music") == .succeeded)
        #expect(await runner.runAppleScript(script, target: "com.apple.Music") == .failed(1))
        let launch = ShellLaunch.plan(appleScript: script, target: "com.apple.Music", account: account)
        #expect(spawner.launches == [launch, launch])
        #expect(spawner.launches.first?.arguments.last == script)
        #expect(spawner.signals == [SIGKILL, SIGKILL])
        #expect(spawner.waits == [.seconds(10), .seconds(10)])
    }

    @Test(
        "an AppleScript check that hangs gets SIGTERM after 10 s, and quitting kills it (R2 of SPEC-FURL-2026-11-10-006)",
        .tags(.negative))
    func appleScriptHangs() async throws {
        let spawner = FakeSpawner([.hangs, .blocks])
        let runner = runner(spawner)
        #expect(await runner.runAppleScript("delay 600", target: "com.apple.Music") == .timedOut)
        #expect(spawner.signals.first == SIGTERM)
        let running = Task { await runner.runAppleScript("delay 600", target: "com.apple.Music") }
        try await waitUntil { spawner.launches.count == 2 && spawner.waits.count >= 3 }
        runner.stopAll()
        #expect(await running.value == .signalled(SIGKILL))
        #expect(await runner.runAppleScript("true", target: "com.apple.Music") == .notStarted(ECANCELED))
    }

    @Test("the leader is reaped only after its group was killed, so the group's ID cannot be reused (review F7)")
    func reapAfterKill() async {
        let ended = FakeSpawner([.exits(0)])
        _ = await runner(ended).run("true")
        #expect(ended.steps == ["KILL", "reap"])
        let hung = FakeSpawner([.ignoresTerm])
        _ = await runner(hung).run("sleep 60")
        #expect(hung.steps == ["TERM", "KILL", "KILL", "reap"])
    }

    @Test("exit 1 is false (R4.b)", .tags(.negative))
    func failure() async {
        #expect(await runner(FakeSpawner([.exits(1 << 8)])).run("false") == .failed(1))
    }

    @Test(
        "a command still running after 10 s gets SIGTERM, then its leftovers SIGKILL, and is false (R5.c)",
        .tags(.negative))
    func timeLimit() async {
        let spawner = FakeSpawner([.hangs])
        #expect(await runner(spawner).run("sleep 30") == .timedOut)
        #expect(spawner.signals == [SIGTERM, SIGKILL])
        #expect(spawner.waits.prefix(2) == [.seconds(10), .seconds(1)])
    }

    @Test("a command that ignores SIGTERM gets SIGKILL 1 s later (RULE-12)", .tags(.negative))
    func ignoresTerm() async {
        let spawner = FakeSpawner([.ignoresTerm])
        #expect(await runner(spawner).run("trap '' TERM; sleep 60") == .timedOut)
        // SIGKILL 1 s after SIGTERM, and once more for what is left of the group before the leader is reaped (F7).
        #expect(spawner.signals == [SIGTERM, SIGKILL, SIGKILL])
    }

    @Test("a command that cannot start is false, and nothing is signalled", .tags(.negative))
    func notStarted() async {
        let spawner = FakeSpawner([.failsToStart(ENOENT)])
        #expect(await runner(spawner).run("true") == .notStarted(ENOENT))
        #expect(spawner.signals.isEmpty)
    }

    @Test("quitting kills every check still running, and starts no new one (R5.e)", .tags(.negative))
    func stopAll() async throws {
        let spawner = FakeSpawner([.blocks, .exits(0)])
        let runner = runner(spawner)
        let running = Task { await runner.run("sleep 600") }
        try await waitUntil { !spawner.waits.isEmpty }
        runner.stopAll()
        #expect(await running.value == .signalled(SIGKILL))
        #expect(spawner.signals.first == SIGKILL)
        #expect(await runner.run("true") == .notStarted(ECANCELED))
        #expect(spawner.launches.count == 1)
    }

    @Test("the spawn puts the command in a group of its own, every signal at its default and none blocked (R5.d)")
    func spawnAttributes() {
        let attributes = PosixSpawner.attributes
        for flag in [POSIX_SPAWN_SETPGROUP, POSIX_SPAWN_SETSIGDEF, POSIX_SPAWN_SETSIGMASK, POSIX_SPAWN_CLOEXEC_DEFAULT]
        {
            #expect(attributes.flags & Int32(flag) != 0, "\(flag)")
        }
        #expect([SIGTERM, SIGHUP, SIGINT, SIGPIPE, SIGCHLD, SIGQUIT].allSatisfy(attributes.defaultSignals.contains))
        #expect(attributes.blockedSignals.isEmpty)
        #expect(
            attributes.standardFiles == [
                PosixSpawner.StandardFile(descriptor: 0, path: "/dev/null", flags: O_RDONLY),
                PosixSpawner.StandardFile(descriptor: 1, path: "/dev/null", flags: O_WRONLY),
                PosixSpawner.StandardFile(descriptor: 2, path: "/dev/null", flags: O_WRONLY),
            ])
    }

    @Test("the account comes from the user database, not the environment")
    func currentAccount() {
        let current = UserAccount.current()
        #expect(current.name == NSUserName())
        #expect(!current.home.isEmpty)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(condition())
    }
}
