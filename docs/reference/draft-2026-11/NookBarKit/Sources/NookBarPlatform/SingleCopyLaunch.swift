import AppKit
import NookBarCore
import os

/// Keeps Furl to one copy (ADR-WS-2026-10-23-001). A copy that starts while another runs brings that one forward and
/// quits before it puts anything in the menu bar or writes a file; the running copy then reopens, which opens Settings.
public enum SingleCopyLaunch {
    /// Returns when this copy keeps running. Otherwise hands over to the copy that started first and ends the process.
    @MainActor public static func handOverIfAnotherCopyRuns(bundle: Bundle = .main) {
        guard let identifier = bundle.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        guard let current = runningCopy(processID: me) else { return }
        // Launch Services lists this copy too, and for a moment a copy that has ended, such as the one a restart
        // after a language change replaces.
        let listed = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0.processIdentifier > 0 && $0.processIdentifier != me }
        let others = listed.compactMap { runningCopy(processID: $0.processIdentifier) }
        guard case .handOver(let processID) = SingleCopy.decision(for: current, running: others),
            let running = listed.first(where: { $0.processIdentifier == processID })
        else { return }
        FurlLog.launch.notice("Furl already runs as process \(processID, privacy: .public); this copy quits")
        // Only an app can pass on the activation macOS gave it for this launch, so this copy makes its
        // NSApplication, though it never finishes launching.
        NSApplication.shared.yieldActivation(to: running)
        running.activate(from: .current, options: [])
        DistributedNotificationCenter.default().postNotificationName(
            handOverName(identifier), object: String(processID), userInfo: nil, deliverImmediately: true)
        // Without AppKit's termination this copy saves nothing.
        exit(0)
    }

    /// When a copy that started later hands over to this one, this copy reopens as after a click on it in the Dock or
    /// Finder.
    public static func observeHandOvers(bundle: Bundle = .main) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: handOverName(bundle.bundleIdentifier ?? ""),
            object: String(ProcessInfo.processInfo.processIdentifier), queue: .main
        ) { _ in
            FurlLog.launch.info("A copy that started later handed over to this one")
            reopen()
        }
    }

    static func handOverName(_ identifier: String) -> Notification.Name {
        Notification.Name("\(identifier).reopen")
    }

    /// Sends this process the reopen Apple event, which AppKit hands to `applicationShouldHandleReopen` as it does for
    /// a click in the Dock. An app may send itself Apple events without the Apple Events entitlement or a prompt; the
    /// ADR rejects the new copy sending the event to the running one, which would need both.
    static func reopen() {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
            targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        do {
            _ = try event.sendEvent(options: .noReply, timeout: 5)
        } catch {
            FurlLog.launch.error("Could not reopen: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The process with this ID and when it started, from the kernel's process table; `nil` once the process has
    /// ended, also while it is a zombie.
    static func runningCopy(processID: Int32) -> RunningCopy? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processID]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_stat != SZOMB
        else { return nil }
        let start = info.kp_proc.p_starttime
        return RunningCopy(
            processID: processID,
            started: Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000))
    }
}
