// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Reads the Agents list's source, adds up its connections and words its page, off the main actor (views.md §14.5). The
/// drawn text of each cell is built here too (`AgentWords`), so the main actor only compares and publishes a page.
///
/// Every read is worded whole. The list is of what runs now, a few rows on most Macs, and every row reads against the
/// time, so there is nothing a cache would spare. It keeps nothing: what one read leaves for the next is in the `Read`
/// it gives, and the feed keeps it only of a read it publishes, so one that is dropped leaves no trace.
struct AgentsWording: Sendable {
    let source: AgentsSource
    let context: SentenceContext

    /// One read: the page, and what the feed keeps of it once it is published.
    struct Read: Sendable {
        let page: AgentsPage
        /// The session behind each of its rows that has one.
        let sessions: [AgentRow.Identity: SessionID]
        /// The number of everything it lists.
        let identities: AgentsIdentities
        /// How many sessions were left out because their parts cannot be right.
        let refused: Int
    }

    /// The page at a moment, with whether the Mac was offline then. `identities` are those of the read published last,
    /// so that a row on both pages is one row.
    @concurrent
    func read(at moment: Date, isOffline: Bool, identities: AgentsIdentities) async -> Read {
        let reading = await source.reading(moment)
        var identities = identities
        let today = ActorsToday(
            reading.inputs, dayStart: reading.dayStart, connections: reading.connections, at: moment
        )
        // With no watermark nothing says how far the streams were read, so no connection is taken as evidence.
        let watermark = today.watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        let listed = ListedRun.listed(
            reading.sessions,
            today: today,
            at: watermark,
            countedSince: reading.connectionsCountedSince
        )
        var sessions: [AgentRow.Identity: SessionID] = [:]
        let rows = listed.rows.map { run in
            let id = AgentRow.Identity(identities.number(of: run.run.subject))
            sessions[id] = run.run.subject.session
            return AgentsPageMaker.Row(run: run, id: id)
        }
        var programs: Set<AgentRow.Identity> = []
        let possible = reading.possibleAgents.compactMap { evidence -> AgentsPageMaker.Program? in
            let id = AgentRow.Identity(identities.number(of: evidence.program))
            return programs.insert(id).inserted ? AgentsPageMaker.Program(evidence: evidence, id: id) : nil
        }
        let apps = today.appsRow.map { actor in
            AgentsPageMaker.App(actor: actor, id: identities.number(of: actor.subject))
        }
        identities.endRead()
        let maker = AgentsPageMaker(
            rows: rows,
            possible: possible,
            apps: apps,
            appsSummary: today.appsSummary,
            macOS: today.macOS,
            notices: reading.notices,
            recognizesBots: reading.recognizesBots,
            leftOut: listed.refused,
            behind: Sentence.connectionsBehind(today, context: context),
            // The moment the idle rule had: a length of time the streams were not read through is not said.
            now: watermark.readThrough,
            isOffline: isOffline,
            context: context
        )
        return Read(page: maker.page(), sessions: sessions, identities: identities, refused: listed.refused)
    }
}
