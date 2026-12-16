// SPDX-License-Identifier: Apache-2.0

/// The session service's clock, kept as the time elapsed since the service began, so that any clock can be given:
/// `ContinuousClock` in the app, a clock the test moves by hand in tests. It is never compared with stream time.
struct ServiceClock: Sendable {
    /// The time elapsed since the service began.
    let elapsed: @Sendable () -> Duration
    private let sleeper: @Sendable (Duration) async throws -> Void

    /// Wraps `clock`, counting from now.
    init<C: Clock<Duration>>(_ clock: C) {
        let origin = clock.now
        elapsed = { origin.duration(to: clock.now) }
        sleeper = { deadline in try await clock.sleep(until: origin.advanced(by: deadline), tolerance: nil) }
    }

    /// Waits until `deadline` has elapsed since the service began. Throws if the waiting task is cancelled.
    func sleep(until deadline: Duration) async throws {
        try await sleeper(deadline)
    }
}
