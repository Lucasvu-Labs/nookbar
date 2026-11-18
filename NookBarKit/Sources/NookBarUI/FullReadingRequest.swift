import Foundation

/// Reads the menu bar with every zone shown when Settings › Menu Bar comes to show without a full reading, so that its
/// zones show as wells without Read Again (R2 of SPEC-FURL-2026-11-19-001). While a zone is collapsed, a lease on Always
/// hidden shows every zone without changing the zones the user chose, as `UserDragSync` does after a drag; it ends once
/// the reading is in, and the zones go back to the ones the user chose. One reading at a time, none once a full reading
/// is in, and none while NookBar cannot read the bar.
@MainActor
public final class FullReadingRequest {
    /// How long the request waits for every zone to show under its lease: 40 looks 50 ms apart, as `UserDragSync` waits.
    static let zonesWaitStep: Duration = .milliseconds(50)
    static let maxZonesWaitSteps = UserDragSync.maxZonesWaitSteps

    private let hasFullReading: () -> Bool
    private let canRead: () -> Bool
    private let everyZoneShown: () -> Bool
    private let beginLease: () -> UUID
    private let endLease: (UUID) -> Void
    private let readAndWait: () async -> Void
    private let sleep: @Sendable (Duration) async throws -> Void
    private var lease: UUID?
    private var reading: Task<Void, Never>?
    private var stopped = false

    public init(
        hasFullReading: @escaping () -> Bool,
        canRead: @escaping () -> Bool,
        everyZoneShown: @escaping () -> Bool,
        beginLease: @escaping () -> UUID,
        endLease: @escaping (UUID) -> Void,
        readAndWait: @escaping () async -> Void,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.hasFullReading = hasFullReading
        self.canRead = canRead
        self.everyZoneShown = everyZoneShown
        self.beginLease = beginLease
        self.endLease = endLease
        self.readAndWait = readAndWait
        self.sleep = sleep
    }

    /// Reads the bar with every zone shown, unless a full reading is in, NookBar cannot read the bar, or the reading this
    /// request started still runs.
    public func request() {
        guard !stopped, reading == nil, !hasFullReading(), canRead() else { return }
        if !everyZoneShown() {
            lease = beginLease()
        }
        reading = Task { @MainActor [weak self] in
            await self?.read()
        }
    }

    /// Ends the reading under way, and its lease at once, as NookBar quits.
    public func stop() {
        stopped = true
        reading?.cancel()
        reading = nil
        releaseLease()
    }

    /// Waits for every zone to show, reads the bar if it does, then ends the lease; a stopped request leaves both to
    /// `stop()`.
    private func read() async {
        var looks = 0
        while !Task.isCancelled, !everyZoneShown(), looks < Self.maxZonesWaitSteps {
            looks += 1
            do {
                try await pause(sleep, for: Self.zonesWaitStep)
            } catch {
                return
            }
        }
        guard !Task.isCancelled else { return }
        if everyZoneShown() {
            await readAndWait()
            guard !Task.isCancelled else { return }
        }
        reading = nil
        releaseLease()
    }

    private func releaseLease() {
        guard let lease else { return }
        self.lease = nil
        endLease(lease)
    }
}
