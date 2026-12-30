// SPDX-License-Identifier: Apache-2.0

/// What the fork watch may spend (architecture §16.9): a budget that refills each second and allows a burst, so the
/// watch's cost is bounded whatever the processes it watches do.
///
/// It counts in reads: one call through a seam (a process read, a listing of a process's children, a read of a
/// process's sockets, a watch started), and each round as `perRound` reads, for its timer, its hops between the
/// provider and its queue, and its pass, which cost more than its reads. It holds at most `burst` and gains
/// `perSecond` each second, in proportion to the time passed. A round is charged what it read once its reads are done,
/// so it can end in debt, which the time to come pays off. Over any span of `t` seconds the watch therefore spends at
/// most `burst + perSecond × t` and one round's overrun.
///
/// The fork watch spends it in this order (`ForkWatchState`): the work notices ask for (a fork's listing and reads,
/// an exec's read, an exit), then the first reads of the new children found, while anything is left; the polls of
/// children already found only while `reserve` would remain, so a fork that comes finds room for its first reads.
/// Past it, new children are counted and left to the pass, and the polls due move to their next slot, never made up.
/// Pure: the time is what the caller passes.
public struct WatchBudget: Sendable, Equatable {
    /// The budget the live provider runs with. Each of its four values, 800 reads a second, a burst of 9,000, a reserve
    /// of 250 and 13 a round, is to **Verify** on the test Mac: chosen on the development Mac, where a read cost 7 to
    /// 11 µs of CPU with a round's own cost, so that children without end add at most 2% of a core over ten seconds
    /// (9,000 + 10 × 800 reads) and about 10% in any one second (9,000 + 800), while S7's load, forty children one at a
    /// time, each connection held 20 ms, which spent about 9,500 reads in two seconds with a poll every 2 ms, still
    /// fits (§16.9). An agent's ordinary work, two commands a second, spends less than it gains (`ForkPolling`).
    public static let proposed = WatchBudget(perSecond: 800, burst: 9000, reserve: 250, perRound: 13)

    /// A budget that never runs out: for tests of other rules.
    public static let unlimited = WatchBudget(perSecond: 1_000_000_000, burst: 1_000_000_000, reserve: 0, perRound: 0)

    /// Reads gained each second.
    public let perSecond: Int

    /// The most reads held, and so the most spent at once after a quiet spell.
    public let burst: Int

    /// What the polls of children already found leave for the first reads of new ones.
    public let reserve: Int

    /// What a round costs before its reads, counted in reads.
    public let perRound: Int

    /// What it holds, in billionths of a read, as of `asOf`: a read gained every billion nanoseconds per read a second.
    private var held: Int64

    /// The time `held` was counted at, on the continuous clock from the provider's start.
    private var asOf: Duration = .zero

    /// Makes a full budget. Values below zero are zero, and a burst below one round and its reserve is raised to that.
    public init(perSecond: Int, burst: Int, reserve: Int, perRound: Int) {
        self.perSecond = max(0, perSecond)
        self.perRound = max(0, perRound)
        self.reserve = max(0, reserve)
        self.burst = max(burst, self.reserve + self.perRound + 1)
        held = Int64(self.burst) * Self.scale
    }

    /// Billionths of a read in one read.
    private static let scale: Int64 = 1_000_000_000

    /// The whole reads it holds at `now`.
    public func available(at now: Duration) -> Int {
        Int(clamping: heldAt(now) / Self.scale)
    }

    /// The first time, not before the last it was counted at, at which it holds `reads`.
    public func ready(for reads: Int) -> Duration {
        let wanted = Int64(clamping: reads) * Self.scale
        let deficit = wanted - held
        guard deficit > 0 else { return asOf }
        guard perSecond > 0 else { return .seconds(Int64.max / 4) }
        // `perSecond` reads a second is `perSecond` billionths of a read a nanosecond.
        let rate = Int64(perSecond)
        return asOf + .nanoseconds((deficit + rate - 1) / rate)
    }

    /// Counts what it gained up to `now`.
    public mutating func refill(to now: Duration) {
        guard now > asOf else { return }
        held = heldAt(now)
        asOf = now
    }

    /// Spends `reads` at `now`, into debt if it holds less; a debt never grows past one burst.
    public mutating func spend(_ reads: Int, at now: Duration) {
        refill(to: now)
        held = max(-Int64(burst) * Self.scale, held - Int64(clamping: max(0, reads)) * Self.scale)
    }

    /// What it holds at `now`, in billionths of a read, never more than its burst.
    private func heldAt(_ now: Duration) -> Int64 {
        let full = Int64(burst) * Self.scale
        guard now > asOf, perSecond > 0 else { return min(held, full) }
        let passed = (now - asOf).nanoseconds
        let rate = Int64(perSecond)
        // A spell that pays the whole shortfall fills it; a shorter one gains less than the shortfall and a read, so
        // the product cannot overflow.
        guard passed < (full - held + rate - 1) / rate else { return full }
        return held + rate * passed
    }
}
