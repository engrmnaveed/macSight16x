// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Reads the Agents list's source, adds up its connections and words its page, off the main actor (views.md §14.5). The
/// drawn text of each cell is built here too (`AgentWords`), so the main actor only compares and publishes a page.
///
/// Every read is worded whole. The list is of what runs now, a few rows on most Macs, and every row reads against the
/// time, so there is nothing a cache would spare.
actor AgentsWording {
    private static var log: SightLog {
        SightLog(.presentation)
    }

    private let source: AgentsSource
    private let context: SentenceContext
    private var identities = AgentsIdentities()
    private var lastRefused = 0

    /// One read: the page, and the session behind each of its rows that has one.
    struct Read: Sendable {
        let page: AgentsPage
        let sessions: [AgentRow.Identity: SessionID]
    }

    init(source: AgentsSource, context: SentenceContext) {
        self.source = source
        self.context = context
    }

    /// The page at a moment, with whether the Mac was offline then.
    func read(at moment: Date, isOffline: Bool) async -> Read {
        let reading = await source.reading(moment)
        let today = ActorsToday(reading.inputs)
        // With no watermark nothing says how far the streams were read, so no connection is taken as evidence.
        let watermark = today.watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        let listed = ListedRun.listed(reading.sessions, today: today, at: watermark)
        note(refused: listed.refused)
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
        let apps = (today.apps + today.otherAccounts).map { actor in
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
            now: moment,
            isOffline: isOffline,
            context: context
        )
        return Read(page: maker.page(), sessions: sessions)
    }

    /// Logs how many sessions were left out because their parts cannot be right, when that changes.
    private func note(refused: Int) {
        guard refused != lastRefused else { return }
        lastRefused = refused
        Self.log.error("Agents list: \(refused, privacy: .public) sessions left out, their parts cannot be right")
    }
}
