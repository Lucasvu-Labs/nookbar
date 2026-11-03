import AppKit
import Darwin
import NookBarCore
import os

/// The single-copy check that runs first in `AppDelegate.main()`, before any status item, window or file
/// (ADR-WS-2026-10-23-001). The choice of copy is `CopyElection` in NookBarCore; this reads the processes and hands over.
public enum SingleCopyLaunch {
    /// Returns when no earlier copy runs. Otherwise brings the earlier copy forward, asks it to open Settings and
    /// exits with status 0 without AppKit's termination, so this copy saves nothing.
    @MainActor
    public static func handOverIfAnotherCopyRuns(bundleIdentifier: String) {
        guard let this = thisCopy() else { return }
        switch CopyElection.decide(this: this, others: otherCopies(bundleIdentifier: bundleIdentifier)) {
        case .keepRunning:
            return
        case .handOver(let earlier):
            handOver(to: earlier, bundleIdentifier: bundleIdentifier)
        }
    }

    /// This process as a running copy.
    public static func thisCopy() -> RunningCopy? {
        let pid = getpid()
        return startTime(of: pid).map { RunningCopy(processIdentifier: pid, startTime: $0) }
    }

    /// The live copies with this bundle identifier other than this process.
    public static func otherCopies(bundleIdentifier: String) -> [RunningCopy] {
        let pid = getpid()
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).compactMap { app in
            let other = app.processIdentifier
            guard other != pid, let start = startTime(of: other) else { return nil }
            return RunningCopy(processIdentifier: other, startTime: start)
        }
    }

    /// When a live process started, or nil once it has ended or is a zombie: Launch Services can list a copy for a
    /// moment after its process ended.
    public static func startTime(of pid: Int32) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        guard Int32(info.kp_proc.p_stat) != SZOMB else { return nil }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }

    @MainActor
    private static func handOver(to earlier: RunningCopy, bundleIdentifier: String) -> Never {
        let app = NSApplication.shared
        if let running = NSRunningApplication(processIdentifier: earlier.processIdentifier) {
            app.yieldActivation(to: running)
            running.activate(from: .current, options: [])
        }
        ReopenRequests.post(bundleIdentifier: bundleIdentifier, to: earlier.processIdentifier)
        NookBarLog.app.notice(
            "Another copy runs as process \(earlier.processIdentifier, privacy: .public); handed over")
        exit(0)
    }
}
