// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet

/// The copy guide's sample day as its pages are told of it, at any moment of the day: one source for Activity and
/// Network (`source`), as the store is in live mode, so the two can never disagree.
///
/// It is told as a live source tells a day (`LedgerInputs`): each change of the day once, going on from where it was
/// told to before. The sample day is one book. Nobody erases it, its browsers stay the same, and demo mode's clock is
/// the scenario's, which has one day. All of it can be read, and nothing of it is ever closed. What it says of itself,
/// how it learns of a connection and whose it reads, is what watched the day's connections (`DemoObserver`).
///
/// It reads nothing of the Mac and no clock: the caller passes the moment.
public struct DemoDayTelling: Sendable {
    private let activity: DemoActivity
    private let book: LedgerBook

    /// What the day's observer can know, which is known before the day is read.
    public let coverage: DayCoverage

    /// Makes the telling of the sample day's activity.
    public init(scenario: DemoScenario, activity: DemoActivity) {
        self.activity = activity
        book = LedgerBook(midnight: scenario.dayStart, erased: nil, edition: 1)
        coverage = DayCoverage([activity.observer.capabilities])
    }

    /// The day as a page's source. Its observer looks whenever it should and reads all it is meant to.
    public var source: DaySource {
        DaySource(
            browsers: .sampleDay,
            coverage: coverage,
            tell: { tell(from: $0, at: $1) },
            state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
        )
    }

    /// What the day has gained since a position, as it stood at `moment`, with a watermark that has read both of demo
    /// mode's streams through it. With no position, one of another book, or one past `moment`, as when the clock was
    /// set back, it is the day from its start.
    public func tell(from position: LedgerPosition?, at moment: Date) -> DayTelling {
        DayTelling(
            inputs: inputs(after: position, at: moment),
            begun: activity.sessionStarts(through: moment),
            coverage: coverage
        )
    }

    private func inputs(after position: LedgerPosition?, at moment: Date) -> LedgerInputs {
        let inputs = activity.inputs(through: moment)
        // Every input but the watermark, which comes last, is a change, and an earlier moment's changes begin a later
        // one's. So how many were told is how far the day was told.
        let mark = UInt64(inputs.count - 1)
        guard let position, position.book == book, position.mark <= mark else {
            return LedgerInputs(
                book: book,
                mark: mark,
                inputs: inputs,
                coverage: coverage.weakest?.existence,
                isOwnProcessesOnly: coverage.isOwnProcessesOnly
            )
        }
        return LedgerInputs(
            after: position,
            mark: mark,
            inputs: Array(inputs.dropFirst(Int(position.mark))),
            coverage: coverage.weakest?.existence,
            isOwnProcessesOnly: coverage.isOwnProcessesOnly
        )
    }
}
