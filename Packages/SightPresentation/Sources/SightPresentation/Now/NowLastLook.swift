// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// When the person last looked at the Now page, which "Since you last looked" goes by (docs/engineering/views.md
/// §16.4).
///
/// **The last look is how far the connections had been read** in the last read that the page showed, and not the
/// moment the page went out of sight. The page is read once a minute, and a connection can take half a minute to reach
/// the store. What came between that read and the page's going was never on it, and by the later moment it would never
/// be told as new. So a stay in which no read was shown is no look.
///
/// **It is held in memory only,** never stored and never logged at any level: when a person looks is a fact about the
/// person, and Sight watches software, never people. Printing this shows none of it.
///
/// It outlives the feed of the page, which is made anew each time the window opens. Whoever makes the feeds holds one
/// for the run of the app and gives it to each.
@MainActor
public final class NowLastLook {
    /// The last look, or `nil` where the page has shown nothing yet in this run of the app. While a person looks, it is
    /// the look before.
    var moment: Date? {
        budget.moment
    }

    private(set) var budget = LookBudget()

    /// How far the connections had been read in the last read that the page showed since it came into sight, or `nil`
    /// where it showed none.
    private var seen: Date?

    private let stays: Bool

    init(_ budget: LookBudget, stays: Bool = false) {
        self.budget = budget
        self.stays = stays
    }

    /// Makes one for a run of the app, with no look yet.
    public init() {
        stays = false
    }

    /// Makes one that is always the same moment, whatever the page shows: demo mode's, whose clock stands still, so
    /// that nothing would be newer than a look at it.
    public init(staysAt moment: Date) {
        budget = LookBudget(moment)
        stays = true
    }

    /// The page shows a read that was made at a moment, with how far the connections had been read by then.
    ///
    /// Where that is not known the page says that connections aren't visible, and there is no line to have seen: it is
    /// no look, and what was seen before it stands.
    func showed(connectionsReadThrough through: Observed<Date>, at moment: Date) {
        guard case let .known(through) = through else { return }
        seen = min(through, moment)
    }

    /// The day was reset, even if there is no window.
    func begin(keepingLook: Bool) {
        seen = nil
        budget = LookBudget(stays || keepingLook ? moment : nil, clock: budget.clock)
    }

    public func forget() {
        begin(keepingLook: false)
    }

    /// A later attempt can exhaust the same look after an earlier read was shown.
    func ended() {
        guard let seen else { return }
        self.seen = nil
        if !stays, !budget.exhausted, moment != seen {
            budget = LookBudget(seen, clock: budget.clock)
        }
    }
}

extension NowLastLook: PlaceholderPrinting {
    /// A fixed placeholder. The moment is never printed.
    public nonisolated static let placeholder = "<last look>"
}
