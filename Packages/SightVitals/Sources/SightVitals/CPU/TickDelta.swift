// SPDX-License-Identifier: Apache-2.0

/// Ticks spent in each state over one interval, for one core or added up over several.
struct TickDelta: Sendable, Hashable {
    /// A forward step at least this large is a counter that went backwards.
    ///
    /// The counters are 32 bits wide, so a step is taken modulo 2³², which makes a counter that wrapped come out
    /// right. At 100 ticks a second a counter needs about 248 days of awake time to move 2³¹ ticks, while two reads
    /// with nothing between them are at most an hour apart (`SamplingRule.longestInterval`). A larger step is a
    /// counter that went backwards: one that was reset, or, as a core's idle counter does now and then, one that read
    /// ahead, by up to 103 ticks in the reads measured, and was then corrected (docs/engineering/vitals/cpu.md §3).
    static let largestStep: UInt32 = 1 << 31

    /// The empty interval.
    static let zero = TickDelta(user: 0, system: 0, idle: 0, nice: 0)

    var user: UInt64
    var system: UInt64
    var idle: UInt64
    var nice: UInt64

    init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    /// The ticks from one read of a core's counters to the next, or `nil` when a counter went backwards.
    init?(from old: CPUTicks, to new: CPUTicks) {
        guard let user = Self.step(old.user, new.user),
              let system = Self.step(old.system, new.system),
              let idle = Self.step(old.idle, new.idle),
              let nice = Self.step(old.nice, new.nice)
        else { return nil }
        self.init(user: user, system: system, idle: idle, nice: nice)
    }

    /// Every tick in the interval, in any state.
    var total: UInt64 {
        user + system + idle + nice
    }

    /// Ticks spent running code: user, nice and system.
    var busy: UInt64 {
        user + nice + system
    }

    /// The two intervals added up, as for two cores.
    static func + (lhs: TickDelta, rhs: TickDelta) -> TickDelta {
        TickDelta(
            user: lhs.user + rhs.user,
            system: lhs.system + rhs.system,
            idle: lhs.idle + rhs.idle,
            nice: lhs.nice + rhs.nice
        )
    }

    /// Adds another interval's ticks to these.
    static func += (lhs: inout TickDelta, rhs: TickDelta) {
        lhs = lhs + rhs
    }

    /// One counter's step, with wrapping arithmetic, or `nil` when it went backwards.
    private static func step(_ old: UInt32, _ new: UInt32) -> UInt64? {
        let step = new &- old
        return step < largestStep ? UInt64(step) : nil
    }
}
