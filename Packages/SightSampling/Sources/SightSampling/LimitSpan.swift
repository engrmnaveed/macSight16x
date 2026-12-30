// SPDX-License-Identifier: Apache-2.0

/// A span in which the provider was at one of its two limits, on the continuous clock from its start (architecture
/// §16.9). Nothing else says so: the looks go on, and a connection nobody saw looks like a quiet Mac.
///
/// **The most sockets a look reads.** Looks that stop there make one (`LookLimit`).
///
/// **What the fork watch follows between two looks.** Its budget or its room held something back, so a short-lived
/// program may have been missed, and its connections with it. Six signs make one
/// (`ForkWatchState.noteLimit(from:to:)`):
/// - the budget held a poll past its slot, from the slot until it held the poll's round;
/// - a poll due was put off for want of budget;
/// - a round left a new child to the pass, or could not watch one, for want of room;
/// - notices were left with the watch for want of budget, from when they were left until it held a round for them;
/// - a round left forks or execs already taken, or processes a look asked to watch, to a later one for want of budget;
/// - a look found more descendants of a focus process than are watched.
///
/// A poll that only a look made late is none of them.
public struct LimitSpan: Sendable, Hashable {
    /// Two signs less than this apart are one span, and the provider reads as behind a cap for this long after one.
    /// It is four of the times the flow pipeline takes the provider's status in, so while the Mac is awake no span ends
    /// and is replaced between two of them. After a sleep one can be, where a new one begins before the pipeline asks
    /// again: what the one before it grew since the last question is then told to nobody, some seconds of it.
    public static let joinedWithin: Duration = .seconds(60)

    /// When the first sign began. It never moves: what is stored of a span that grows is found by it.
    public let from: Duration

    /// When the latest sign ended, never before `from`.
    public private(set) var to: Duration

    /// Makes a span; an end before its start is its start.
    public init(from: Duration, to: Duration) {
        self.from = from
        self.to = max(from, to)
    }

    /// Makes the span of a sign that is one moment.
    public init(at moment: Duration) {
        self.init(from: moment, to: moment)
    }

    /// The span with one more sign: this one, grown to the sign's end, or, where the sign began `joinedWithin` or more
    /// after this one's end, one of its own. A sign from before this span began does not move its start.
    func joined(with sign: LimitSpan) -> LimitSpan {
        guard sign.from < to + Self.joinedWithin else { return sign }
        return LimitSpan(from: from, to: max(to, sign.to))
    }
}
