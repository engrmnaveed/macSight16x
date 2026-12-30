// SPDX-License-Identifier: Apache-2.0

/// When the fork watch reads a child it found again (architecture §16.9): at once, then on every slot of a 10 ms grid
/// up to 100 ms after it was found, then on every slot of a 20 ms grid up to a second, then never: from there the pass
/// has it.
///
/// Two slots are never more than 20 ms apart (`slowInterval`), and a read on time comes at most 1 ms after its slot
/// (`SamplingProvider.pollLeeway`). So two reads on time are never more than 21 ms apart, and a connection the child
/// holds for longer than that meanwhile is open at one of them. One held for less may open and close between two,
/// unseen. A child that changes its program while it is watched is read then, not at its next slot (`ForkWatchState`).
///
/// A child that stays costs 56 reads, then nothing more than any process. The slots lie on one grid counted from
/// the provider's start, the same for every child, so the reads of all the children polled at once fall due together
/// and share a round: at most 100 rounds a second while one is young, 50 once every child polled is past its first
/// 100 ms. A read that came late (a look held the fork watch, or its budget was spent) is not made up: the next is the
/// first slot after it.
public enum ForkPolling {
    /// The time between reads while a child is young, and the step of the grid they lie on.
    public static let fastInterval: Duration = .milliseconds(10)

    /// How long after it was found a child is read every `fastInterval`.
    public static let fastSpan: Duration = .milliseconds(100)

    /// The time between reads after that, and the step of the grid they lie on.
    public static let slowInterval: Duration = .milliseconds(20)

    /// How long after it was found a child is read at all.
    public static let span: Duration = .seconds(1)

    /// When a child found at `found` and last read at `last` is read next, or `nil` once it is left to the pass: the
    /// first slot after `last` on the 10 ms grid while that is within `fastSpan` of `found`, else the first after it on
    /// the 20 ms grid, while that is within `span`.
    public static func next(found: Duration, after last: Duration) -> Duration? {
        let last = max(last, found)
        let fastEnd = found + fastSpan
        var next = slot(after: last, step: fastInterval)
        if next > fastEnd {
            next = slot(after: last, step: slowInterval)
        }
        return next <= found + span ? next : nil
    }

    /// The first whole multiple of `step`, counted from the provider's start, strictly after `time`.
    static func slot(after time: Duration, step: Duration) -> Duration {
        let count = max(.zero, time).nanoseconds / step.nanoseconds + 1
        return .nanoseconds(count * step.nanoseconds)
    }

    /// The first whole multiple of `step` at or after `time`.
    static func slot(atOrAfter time: Duration, step: Duration) -> Duration {
        let nanoseconds = max(.zero, time).nanoseconds
        let count = (nanoseconds + step.nanoseconds - 1) / step.nanoseconds
        return .nanoseconds(count * step.nanoseconds)
    }
}
