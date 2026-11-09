import Darwin
import Synchronization
import Testing

@testable import NookBarPlatform

/// `waitpid` with `WNOHANG` as a script: each call takes the next answer (the process ID once there is nothing left)
/// and is recorded. No process runs in these tests (Q14 of slice 9).
final class ScriptedReaper: Sendable {
    private let state: Mutex<(answers: [Int32], calls: [Int32])>

    init(_ answers: [Int32]) {
        state = Mutex((answers: answers, calls: []))
    }

    var calls: [Int32] { state.withLock { $0.calls } }

    func collect(_ pid: Int32) -> Int32 {
        state.withLock { state in
            state.calls.append(pid)
            return state.answers.isEmpty ? pid : state.answers.removeFirst()
        }
    }
}

@Suite struct ExitWatchesTests {
    /// The usual end: the check's status was delivered, and `reap` collects the process at once.
    @Test func reapsAnEndedProcess() async {
        let reaper = ScriptedReaper([40])
        let watches = ExitWatches(collect: { reaper.collect($0) })
        watches.track(40)
        watches.finish(40, status: 0)
        #expect(await watches.wait(for: 40, within: .seconds(1)) == 0)
        watches.reap(40)
        #expect(reaper.calls == [40])
        #expect(watches.watched == 0)
    }

    /// Review F9: a process still stuck when `reap` comes after SIGKILL is reaped as it ends, not left a zombie.
    @Test func reapsAProcessThatEndsAfterItsReap() {
        let reaper = ScriptedReaper([0, 41])
        let watches = ExitWatches(collect: { reaper.collect($0) })
        watches.track(41)
        watches.reap(41)
        #expect(reaper.calls == [41])
        watches.finish(41, status: 9)
        #expect(reaper.calls == [41, 41])
        #expect(watches.watched == 0)
    }

    /// Review F9: the process ended between `reap`'s look and its note, after its thread had seen it end, so `reap`
    /// collects it itself.
    @Test func reapsAProcessThatEndsDuringItsReap() {
        let reaper = ScriptedReaper([0, 42])
        let watches = ExitWatches(collect: { reaper.collect($0) })
        watches.track(42)
        watches.finish(42, status: 9)
        watches.reap(42)
        #expect(reaper.calls == [42, 42])
        #expect(watches.watched == 0)
    }

    /// A process that is gone already leaves nothing watched.
    @Test func forgetsAProcessThatIsGone() {
        let reaper = ScriptedReaper([-1])
        let watches = ExitWatches(collect: { reaper.collect($0) })
        watches.track(43)
        watches.reap(43)
        #expect(reaper.calls == [43])
        #expect(watches.watched == 0)
    }
}
