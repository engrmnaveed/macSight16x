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
    struct Origin: Sendable {
        let id: SessionID
        let actor: ActorID
        let isBot: Bool
        let start: AgentRun.Start

        init?(_ run: AgentRun) {
            guard let session = run.subject.session else { return nil }
            id = session
            actor = run.subject.id
            isBot = run.subject.isBot
            start = run.start
        }

        func matches(_ run: OngoingSession) -> Bool {
            run.subject.session == id && run.subject.id == actor && run.subject.isBot == isBot && run.start == start
        }
    }

    struct Read: Sendable {
        let edition: BrowserSessions.Edition
        let page: AgentsPage
        /// The session behind each of its rows that has one.
        let sessions: [AgentRow.Identity: Origin]
        /// The number of everything it lists.
        let identities: AgentsIdentities
        /// How many sessions were left out because their parts cannot be right.
        let refused: Int
        /// Whether what it says of who runs may soon be otherwise with nothing to tell of it
        /// (`SessionsGoingOn.mayChangeSoon`).
        let mayChangeSoon: Bool
    }

    /// The page at a moment, with whether the Mac was offline then, or `nil` where the source could not be read.
    /// `identities` are those of the read published last, so that a row on both pages is one row.
    @concurrent
    func read(
        at moment: Date, isOffline: Bool, identities: AgentsIdentities, recording: RecordingNotice? = nil
    ) async -> Read? {
        guard let (given, edition) = await source.reading(moment) else { return nil }
        let reading = recording == nil ? given : given.runsOnly
        var identities = identities
        let day = ListedDay(reading, at: moment)
        let today = day.today
        var sessions: [AgentRow.Identity: Origin] = [:]
        let rows = day.runs.map { run in
            let id = AgentRow.Identity(identities.number(of: run.run.subject))
            sessions[id] = Origin(run.run)
            return AgentsPageMaker.Row(
                run: run, id: id, isTreatedAsBrowser: reading.isTreatedAsBrowser(run.run.subject)
            )
        }
        var programs: Set<AgentRow.Identity> = []
        let possible = reading.possibleAgents.compactMap { evidence -> AgentsPageMaker.Program? in
            let id = AgentRow.Identity(identities.number(of: evidence.program))
            return programs.insert(id).inserted ? AgentsPageMaker.Program(evidence: evidence, id: id) : nil
        }
        let marked = today.markedApps.compactMap { actor in
            today.mark(of: actor).map { mark in
                AgentsPageMaker.MarkedApp(
                    app: AgentsPageMaker.App(actor: actor, id: identities.number(of: actor.subject)), mark: mark
                )
            }
        }
        let apps = today.appsRow.map { actor in
            AgentsPageMaker.App(actor: actor, id: identities.number(of: actor.subject))
        }
        identities.endRead()
        let maker = AgentsPageMaker(
            rows: rows,
            possible: possible,
            marked: marked, apps: apps, appsSummary: today.appsSummary, macOS: today.macOS,
            notices: reading.notices(context.formatter),
            recognizesBots: reading.recognizesBots,
            leftOut: day.refused,
            lacks: Sentence.connectionsLacking(day, context: context),
            now: day.now,
            isOffline: isOffline,
            context: context,
            warning: recording?.underRows(reading.goingOn, context.formatter)
        )
        return Read(
            edition: edition, page: maker.page(),
            sessions: sessions,
            identities: identities,
            refused: day.refused,
            mayChangeSoon: reading.goingOn.mayChangeSoon
        )
    }
}
