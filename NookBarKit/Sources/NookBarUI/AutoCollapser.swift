import Foundation
import NookBarCore

/// Closes the zones the user opened once the pointer has left the menu bar (HIDE-04, R6): after the delay it asks
/// `AutoCollapse.decide`, and while the answer is to wait, asks again every 2 s. No timer runs while no zone the user
/// opened is shown (PERF-02).
public final class AutoCollapser {
    /// Called when the zones should collapse.
    public var onCollapse: (() -> Void)?

    private let sleep: @Sendable (Duration) async throws -> Void
    private let pointerInMenuBar: () -> Bool
    private let menuOpen: () -> Bool
    private let pinned: () -> Bool
    private var wait: Task<Void, Never>?

    public init(
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        pointerInMenuBar: @escaping () -> Bool,
        menuOpen: @escaping () -> Bool,
        pinned: @escaping () -> Bool = { false }
    ) {
        self.sleep = sleep
        self.pointerInMenuBar = pointerInMenuBar
        self.menuOpen = menuOpen
        self.pinned = pinned
    }

    /// Whether a wait is under way.
    public var isWaiting: Bool {
        wait != nil
    }

    /// Starts waiting `delay`, replacing a wait under way.
    public func start(after delay: Duration) {
        cancel()
        schedule(after: delay)
    }

    private func schedule(after delay: Duration) {
        let sleep = sleep
        wait = Task { @MainActor [weak self] in
            do {
                // Through `pause`, so that the decision comes back to the main actor (slice 3, T7).
                try await pause(sleep, for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.decide()
        }
    }

    private func decide() {
        switch AutoCollapse.decide(pointerInMenuBar: pointerInMenuBar(), menuOpen: menuOpen(), pinned: pinned()) {
        case .collapse:
            wait = nil
            onCollapse?()
        case .wait(let duration):
            schedule(after: duration)
        }
    }

    public func cancel() {
        wait?.cancel()
        wait = nil
    }
}
