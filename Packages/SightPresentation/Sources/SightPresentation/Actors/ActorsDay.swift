// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// A read of the day as Glance and the Now page take it (docs/engineering/views.md §16.3): the Agents list's own day
/// at a moment, the number of each of its rows, what a header says of it, and why nothing can be listed.
///
/// It is the one step from what the source gives (`AgentsReading`) to what the two places say, so that neither can
/// count, number or leave out an agent in a way of its own. It decides no word: the rows are `ActiveRuns`'.
struct ActorsDay: Sendable {
    /// The day as the Agents list has it.
    let listed: ListedDay

    /// What a header says of the day.
    let header: GlanceActorsHeader

    /// The number of every agent and bot listed. One that no row shows has a number too, so that where it comes into
    /// the rows it is the row it was.
    let identities: AgentsIdentities

    private let numbers: [AgentsIdentities.Key: AgentRow.Identity]
    private let reading: AgentsReading
    var goingOn: SessionsGoingOn {
        reading.goingOn
    }

    /// The day that was read, as it is at a moment, which may be later than the one it was read at. `identities` are
    /// those of the read before, so that a row of both reads is one row.
    init(_ reading: AgentsReading, at moment: Date, identities: AgentsIdentities) {
        var identities = identities
        self.reading = reading
        listed = ListedDay(reading, at: moment)
        header = GlanceActorsHeader(listed, gaps: reading.ledger.gaps, at: moment)
        var numbers: [AgentsIdentities.Key: AgentRow.Identity] = [:]
        for run in listed.runs {
            let subject = run.run.subject
            numbers[AgentsIdentities.Key(subject)] = AgentRow.Identity(identities.number(of: subject))
        }
        identities.endRead()
        self.numbers = numbers
        self.identities = identities
    }

    /// Why nothing can be listed, or `nil` where something can: the connections were never read. Then no agent is
    /// listed either, though its program may run, since nothing here could be said of it but that. Where the day came
    /// without its connections (`AgentsReading.closed`) the agents are listed all the same, and `line(listsRows:_:)`
    /// says why nothing more is said of them.
    var notice: GlanceNotice? {
        guard listed.closed == nil else { return nil }
        return switch listed.today.watermark?.connections {
        case .known: nil
        case .unknown(.notCovered): .notWatched
        case .unknown(.notReported), nil: .notVisibleYet
        }
    }

    /// Whether nothing was ever online. It is known only where every connection is told of, since a look can miss one,
    /// and where they were read up to now.
    var hasNothingYet: Bool {
        !listed.isOfLooks && listed.closed == nil && !listed.isBehind && listed.runs.isEmpty
            && listed.today.actors.isEmpty
    }

    /// The one line under the agents of a place, or in their place where it shows no row (`listsRows`): what the day
    /// lacks of its connections, and why an agent that runs may not be there. `nil` where neither is so.
    func line(listsRows: Bool, _ context: SentenceContext) -> Sentence? {
        Sentence.activeRunsNotice(
            reading.notices(context.formatter),
            lacks: Sentence.connectionsLacking(listed, context: context),
            listsRows: listsRows
        )
    }

    /// The agents and bots that a place shows, and its line for the rest.
    func rows(in place: StatusSentence.Place, isOffline: Bool, context: SentenceContext) -> ActiveRuns {
        ActiveRuns(listed, isOffline: isOffline, in: place, context: context)
    }

    /// The number of an agent or bot of this day.
    func number(of run: ListedRun) -> AgentRow.Identity? {
        numbers[AgentsIdentities.Key(run.run.subject)]
    }

    /// The agent or bot with a number, or `nil` when it is not listed any more.
    func run(_ number: AgentRow.Identity) -> ListedRun? {
        listed.runs.first { self.number(of: $0) == number }
    }
}
