// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet

/// The copy guide's sample day as the destinations list reads it (B9), at any moment of the day (M2-13).
///
/// It is the same day Activity reads: its connections are `DemoActivity`'s own inputs, so the two can never disagree.
/// They are told as a live source tells them (`LedgerInputs`): each change of the day once, going on from where it was
/// told to before. The sample day is one book. Nobody erases it, its browsers stay the same, and demo mode's clock is
/// the scenario's, which has one day. What it says of itself, how it learns of a connection and whose it reads, is what
/// watched the day's connections (`DemoObserver`).
///
/// It reads nothing of the Mac and no clock: the caller passes the moment.
public struct DemoNetwork: Sendable {
    private let activity: DemoActivity
    private let book: LedgerBook

    /// Makes the sample day's connections over its activity.
    public init(scenario: DemoScenario, activity: DemoActivity) {
        self.activity = activity
        book = LedgerBook(midnight: scenario.dayStart, erased: nil, edition: 1)
    }

    /// What the day's observer can cover of the host names. It is known before the day is read.
    public var names: Coverage {
        activity.observer.capabilities.coverage.hostName
    }

    /// What the day has gained since a position, as it stood at `moment`, with a watermark that has read both of demo
    /// mode's streams through it. With no position, one of another book, or one past `moment`, as when the clock was
    /// set back, it is the day from its start.
    public func inputs(after position: LedgerPosition?, at moment: Date) -> LedgerInputs {
        let inputs = activity.inputs(through: moment)
        // Every input but the watermark, which comes last, is a change, and an earlier moment's changes begin a later
        // one's. So how many were told is how far the day was told.
        let mark = UInt64(inputs.count - 1)
        let seen = activity.observer.capabilities
        let isOwnProcessesOnly = seen.scope == .sameUser
        guard let position, position.book == book, position.mark <= mark else {
            return LedgerInputs(
                book: book,
                mark: mark,
                inputs: inputs,
                coverage: seen.coverage.existence,
                isOwnProcessesOnly: isOwnProcessesOnly
            )
        }
        return LedgerInputs(
            after: position,
            mark: mark,
            inputs: Array(inputs.dropFirst(Int(position.mark))),
            coverage: seen.coverage.existence,
            isOwnProcessesOnly: isOwnProcessesOnly
        )
    }
}
