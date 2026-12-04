// SPDX-License-Identifier: Apache-2.0

/// How one interval's time divides between running code and idling, as fractions from 0 to 1.
///
/// Nice time counts as user time, so user, system and idle add up to 1.
struct CPUShares: Sendable, Hashable {
    /// Share of the time spent running code: user plus system.
    let usage: Double
    /// Share of the time spent in user mode, nice time included.
    let user: Double
    /// Share of the time spent in the kernel.
    let system: Double
    /// Share of the time spent idle.
    let idle: Double

    /// The shares of an interval, or `nil` for an interval with no ticks, which has none.
    init?(_ delta: TickDelta) {
        guard delta.total > 0 else { return nil }
        let total = Double(delta.total)
        usage = Double(delta.busy) / total
        user = Double(delta.user + delta.nice) / total
        system = Double(delta.system) / total
        idle = Double(delta.idle) / total
    }
}
