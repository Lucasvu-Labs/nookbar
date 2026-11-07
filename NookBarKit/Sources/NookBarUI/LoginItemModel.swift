import Foundation
import NookBarCore
import Observation

/// Open at login in Settings › General and the welcome window's third step (LOGIN-01, LOGIN-02).
@Observable
public final class LoginItemModel {
    /// The status at the last read; Settings and the welcome window read it as they appear.
    public private(set) var status: LoginItemStatus = .notRegistered
    /// What went wrong with the last change, by error domain and code.
    public private(set) var problem: String?
    /// Called with each status read, for the log.
    @ObservationIgnored public var onRead: ((LoginItemStatus) -> Void)?

    @ObservationIgnored private let item: any LoginItemManaging
    /// What the user asked for when a change failed, until a read shows macOS got there (LOGIN-01).
    @ObservationIgnored private var failedChoice: Bool?

    public init(item: any LoginItemManaging) {
        self.item = item
    }

    /// On only when macOS opens NookBar at login: a login item waiting for approval is off (LOGIN-01).
    public var isOn: Bool {
        status == .enabled
    }

    public var needsApproval: Bool {
        status == .requiresApproval
    }

    /// Reads the status; an error clears once macOS is where the user asked, as after approving in Login Items.
    public func refresh() {
        status = item.status
        if let failedChoice, Self.status(status, isWhat: failedChoice) {
            problem = nil
            self.failedChoice = nil
        }
        onRead?(status)
    }

    /// The user's change, and only the user's (LOGIN-02). While macOS waits for approval, turning it on opens Login
    /// Items, where the user approves it, rather than registering again. After a register or unregister NookBar reads
    /// the status again, and an error shows only when macOS did not end up where the user asked.
    public func set(_ on: Bool) {
        refresh()
        if on && needsApproval {
            openSystemSettings()
            return
        }
        guard on != isOn else { return }
        var failure: NSError?
        do {
            if on {
                try item.register()
            } else {
                try item.unregister()
            }
        } catch {
            failure = error as NSError
        }
        refresh()
        if let failure, !Self.status(status, isWhat: on) {
            let code = "\(failure.domain) \(failure.code)"
            problem = String(localized: "Could not change Open at login (\(code)).", bundle: .module)
            failedChoice = on
        } else {
            problem = nil
            failedChoice = nil
        }
    }

    /// Whether `status` is what turning the toggle on or off asks for; a login item waiting for approval was
    /// registered.
    private static func status(_ status: LoginItemStatus, isWhat on: Bool) -> Bool {
        on ? status == .enabled || status == .requiresApproval : status == .notRegistered
    }

    /// Login Items in System Settings, where macOS asks for approval.
    public func openSystemSettings() {
        item.openSystemSettings()
    }
}
