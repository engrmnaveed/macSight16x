// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// What a read of the day tells the header of Glance and of the Now page: what feeds the day, how many agents to
/// count, and how far the streams were read.
struct GlanceActorsHeader: Sendable, Equatable {
    /// What feeds the day. On a day of looks it has how many agents run.
    let protection: StatusFacts.Protection

    /// How many agents are working; bots are not counted (copy guide §8). Not known on a day of looks, nor while a
    /// stream was read less far than now or an agent that runs may have no row (`ListedDay.canBeCounted`).
    let agentsWorking: Observed<Int>

    /// The stretches in which a stream could not observe.
    let gaps: [StreamGap]

    /// How far the streams were read, by the reader's clock where the day is not current by it.
    let watermark: Watermark

    /// The facts of a day asked for at `moment`.
    init(_ day: ListedDay, gaps: [StreamGap], at moment: Date) {
        let mark = day.today.watermark ?? Watermark(
            connections: .unknown(.notReported), processes: .unknown(.notReported), now: moment
        )
        // The rows stay while a stream was read less far than now, and while more may run than are listed, but how many
        // run or work now is then not known.
        func count(_ group: AgentGroup) -> Observed<Int> {
            day.canBeCounted ?.known(day.runs.count { $0.group == group }) : .unknown(.notReported)
        }
        // What feeds the day is told by whether its connections are counted, until the source of a live day says
        // itself what it can know. A filter that is off or has failed is not told of yet (M3-11).
        protection = day.isOfLooks ? .sampled(agentsRunning: count(.running)) : .running
        agentsWorking = day.isOfLooks ? .unknown(.notCovered) : count(.working)
        self.gaps = gaps
        // A source that stands still gives the same watermark each time, whose own now is the last one it knew. Where
        // the day is no longer current by the reader's clock, that clock says so here too, or all would be quiet.
        watermark = day.isCurrent ? mark : Watermark(
            connections: mark.connections, processes: mark.processes, now: max(mark.now, moment)
        )
    }
}

extension GlanceStatus {
    /// The two lines at the top of Glance and of the Now page (copy guide §4), from what the last read of the day told,
    /// or with none, as before the first read and in a build with no source of connections, "Vitals are live." alone.
    ///
    /// `holds` is what waits for the person, from the queue that the hold prompt reads, so that the header never says
    /// that all is quiet beside a prompt.
    ///
    /// `newestNotable` is when something worth a look last happened, or `nil` where the caller has no such moment to
    /// tell. Only the Now page says since when nothing was new.
    init(
        _ header: GlanceActorsHeader?,
        in place: StatusSentence.Place = .glance,
        connectivity: NetworkConnectivity?,
        holds: StatusFacts.Holds?,
        newestNotable: Date? = nil,
        now: Date,
        context: SentenceContext?
    ) {
        let facts = try? StatusFacts(
            // Something held means that something holds, whatever else is known.
            protection: holds == nil ? header?.protection ?? .notTurnedOn : .running,
            holds: holds,
            // Nothing is stopped until there are scopes (M3-02).
            latestStop: nil,
            // Nothing can pause an agent until M3-11, so it is known that none is.
            agentsPaused: .known(false),
            // Nothing waits in review until there is a review (M3-08).
            toReview: .known(0),
            // Nobody is named as keeping the Mac busy until the load is told by actor (M2-15).
            busy: .known(nil),
            agentsWorking: header?.agentsWorking ?? .unknown(.notReported),
            connectivity: connectivity,
            newestNotable: newestNotable,
            gaps: header?.gaps ?? [],
            watermark: header?.watermark ?? Watermark(
                connections: .unknown(.notReported), processes: .unknown(.notReported), now: now
            )
        )
        guard let facts, let context else {
            self.init(
                sentence: GlanceStatusText.sentence,
                detail: GlanceStatusText.detail(connectivity: connectivity)
            )
            return
        }
        let lines = StatusSentence.lines(facts, in: place, context: context)
        self.init(sentence: lines.sentence.text, detail: lines.detail?.text)
    }
}
