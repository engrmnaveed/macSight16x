// SPDX-License-Identifier: Apache-2.0

/// When looks stopped at the most sockets one reads, as one span (`LimitSpan`, architecture §16.9). Pure.
///
/// Such a look leaves programs unread, and they stay unread until a look reads them all. So from the first of them to
/// that look a connection of theirs that opened and closed may have been missed, and no event of the streams says so:
/// one that was open says that it is no longer sighted. Two such times less than `LimitSpan.joinedWithin` apart are
/// one.
///
/// Where a look after one of them came late, or followed a look that failed or a time turned off, nobody looked for a
/// while. The connection stream has a gap for that, and the span ends where the gap begins.
public struct LookLimit: Sendable, Equatable {
    /// The latest span, or `nil` when no look ever stopped there.
    public private(set) var span: LimitSpan?

    /// When the latest look that completed began, if it stopped there.
    private var cutSince: Duration?

    /// Makes one of no look.
    public init() {}

    /// Notes a look that completed: when it began, whether it stopped at the cap on sockets, and when the gap that it
    /// sent on the connection stream began, or `nil` where it sent none.
    public mutating func note(lookAt began: Duration, isCut: Bool, gapFrom: Duration?) {
        if let cutSince {
            join(LimitSpan(from: cutSince, to: gapFrom ?? began))
        }
        if isCut {
            join(LimitSpan(at: began))
        }
        cutSince = isCut ? began : nil
    }

    /// Notes a round of the fork watch that sent its events. The gap of a late look begins at the latest of them, so
    /// what lies between the look that stopped there and that round is told now: where the late look stops there too,
    /// a minute on or more, its own span takes this one's place.
    public mutating func note(roundAt began: Duration) {
        guard let cutSince else { return }
        join(LimitSpan(from: cutSince, to: began))
    }

    private mutating func join(_ sign: LimitSpan) {
        span = span?.joined(with: sign) ?? sign
    }
}

extension SamplingCore {
    /// Notes that a look completed: whether it stopped at the cap on sockets, and that it is the latest that sent its
    /// events. A gap that it sent begins at the look or the round that was the latest until then (`GapRules.gap`).
    mutating func noteCompleted(_ outcome: LookOutcome, of plan: LookPlan) {
        let began = plan.start.elapsed
        let hasGap = outcome.connectionEvents.first?.reportedGap != nil
        lookLimit.note(
            lookAt: began,
            isCut: outcome.counts?.socketsHitCap == true,
            gapFrom: hasGap ? lastEmittedElapsed : nil
        )
        (lastEmittedElapsed, lastCompletedLookElapsed) = (began, began)
    }
}
