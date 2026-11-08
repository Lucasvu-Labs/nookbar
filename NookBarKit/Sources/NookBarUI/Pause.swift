import Foundation

/// Waits `duration` with `sleep` on the global executor, so that the caller comes back to its own actor once the
/// `await` ends: the compiler hops back after a call to a `@concurrent` function. An injected sleep closure, awaited
/// directly, returned off the main actor in the app, and the main-actor code after it ran on the cooperative pool
/// (slice 3, T7; slice 4, 2026-11-08), where AppKit's status items crash.
@concurrent
nonisolated func pause(_ sleep: @Sendable (Duration) async throws -> Void, for duration: Duration) async throws {
    try await sleep(duration)
}
