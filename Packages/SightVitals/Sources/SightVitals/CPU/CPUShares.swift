// SPDX-License-Identifier: Apache-2.0

/// How much of one interval's time went to running code, as fractions from 0 to 1.
///
/// Nice time counts as user time, so usage is user plus system, and the rest of the interval was idle.
struct CPUShares: Sendable, Hashable {
    /// Share of the time spent running code: user plus system.
    let usage: Double
    /// Share of the time spent in user mode, nice time included.
    let user: Double
    /// Share of the time spent in the kernel.
    let system: Double

    /// The shares of an interval, or `nil` for an interval with no ticks, which has none.
    init?(_ delta: TickDelta) {
        guard delta.total > 0 else { return nil }
        let total = Double(delta.total)
        usage = Double(delta.busy) / total
        user = Double(delta.user + delta.nice) / total
        system = Double(delta.system) / total
    }
}
