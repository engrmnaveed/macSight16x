// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A stretch in which Sight learned that a connection was made only by looking from time to time, so one that began and
/// ended between two looks was missed.
///
/// It is no gap (`ObservationGap`): Sight was observing, and the connections it saw are among the inputs. So the
/// timeline goes on through it, and only what a total claims is changed by it (`CoveredTime`). Whoever feeds the
/// timeline's inputs gives one for each stretch in which no source told of every connection.
public struct LookedOnly: Sendable, Hashable {
    /// When it began. It is what tells two stretches apart: one given while it goes on is given again once it is over.
    public let from: Date

    /// When it was over, or `nil` while it goes on.
    public let to: Date?

    /// The longest time between two looks, or `nil` when that is not known. A connection shorter than this can have
    /// been missed.
    public let interval: Duration?

    /// Makes a stretch, or `nil` when it would end before it starts or either time is not a number, as for a gap.
    public init?(from: Date, to: Date?, interval: Duration?) {
        guard !from.timeIntervalSinceReferenceDate.isNaN, to.map({ from <= $0 }) ?? true else { return nil }
        self.from = from
        self.to = to
        self.interval = interval
    }

    /// What this and another account of the same stretch say together, whichever came first: when it was over, if one
    /// of them says so, the later if both do, and the longer time between looks.
    func joined(with other: LookedOnly) -> LookedOnly {
        LookedOnly(
            start: from,
            end: [to, other.to].compactMap(\.self).max(),
            interval: [interval, other.interval].compactMap(\.self).max()
        )
    }

    private init(start: Date, end: Date?, interval: Duration?) {
        from = start
        to = end
        self.interval = interval
    }
}
