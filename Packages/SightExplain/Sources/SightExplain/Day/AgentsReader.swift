// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Reads who runs, for every page that says so: the Agents list, Glance, the Now page, and the page of a session. The
/// app makes one, over the day that is stored and the session engine, and all of them read it.
///
/// The day is kept between their reads, also while none is in sight, so that each costs what the day gained since the
/// last (docs/engineering/views.md §14.5).
public struct AgentsReader: Sendable {
    let keeper: ActorsKeeper
    public var browsers: BrowserSessions {
        keeper.source.browsers
    }

    /// Makes a reader over a source of the day that no other page has, and what says who goes on now.
    public init(source: DaySource, running: RunningSessions) {
        keeper = ActorsKeeper(source: source, running: running)
        source.browsers.watch(keeper) { keeper, _ in
            Task { await keeper.discardOldDay() }
        }
    }

    /// Everything the pages that list who runs read, as it stood at a moment, or `nil` when there is nothing to give:
    /// the task it was asked in was cancelled, or the source gave what it was not asked for.
    public func reading(at moment: Date) async -> AgentsReading? {
        await keeper.reading(at: moment)
    }

    /// Everything the page of one session reads, or `nil` as well when the session does not go on then: the way back
    /// is the list.
    public func reading(of session: SessionID, at moment: Date) async -> AgentSessionReading? {
        await keeper.reading(of: session, at: moment)
    }

    /// The person's erase of the activity is done. What is kept of the day goes at once, and not at the next read,
    /// which there may not be for hours. Called while the erase is still to come, it would be read again.
    public func dayBeganAgain() async {
        await browsers.beginAgain()
        await keeper.discardOldDay()
        await keeper.source.stored?.discardOldDay()
    }
}
