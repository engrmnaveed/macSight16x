// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Makes the page of one session (B7) from what one read of its source gave, off the main actor (views.md §14.11).
///
/// Everything on the page about its connections comes from one day of the session's own ledger, so the sentence, the
/// caption, the rows, the lane and the marks speak of the same connections over the same time. It decides nothing about
/// an agent: the header is the session's row in the Agents list (`ListedRun`), and every word is `SightExplain`'s.
///
/// It is kept with the page it made: when the next read fails, `page(standingAt:)` gives the same page as it was last
/// read, which says so and nowhere says "now".
struct AgentSessionPageMaker {
    /// When the source was read.
    let moment: Date

    /// The number of each place on the page, for the page of the next read, so that a row stays the same row.
    let identities: NetworkIdentities

    private let id: AgentRow.Identity
    private let reading: AgentSessionReading
    private let context: SentenceContext
    /// The session as the Agents list has it.
    private let listed: ListedRun
    /// The moment every length of time ends at, as in the list (`AgentsWording.read`).
    private let readThrough: Date
    private let day: LedgerDay
    private let commands: SessionCommands?
    private let summary: SessionSummary
    private let ledger: AgentSessionLedger?

    /// Reads the parts of a page from what its source gave at `moment`, or gives `nil` where they cannot be right, as
    /// the list leaves such a session out: there is no page to show then.
    ///
    /// `id` is the session's row in the list, and `identities` those of the page before.
    init?(
        _ reading: AgentSessionReading,
        at moment: Date,
        id: AgentRow.Identity,
        identities: NetworkIdentities,
        context: SentenceContext
    ) {
        let today = ActorsToday(reading.inputs, dayStart: reading.dayStart, at: moment)
        // With no watermark nothing says how far the streams were read, so no connection is taken as evidence.
        let watermark = today.watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        let listed = ListedRun.listed(
            [reading.session],
            today: today,
            at: watermark,
            countedSince: reading.connectionsCountedSince
        )
        let day = reading.day(at: moment)
        let commands = reading.commands(in: day)
        let ran = commands?.total ?? Figure(notKnown: .notCovered)
        guard let run = listed.rows.first,
              let summary = try? SessionSummary(day, of: reading.session.subject, commands: ran)
        else { return nil }
        var identities = identities
        self.moment = moment
        self.id = id
        self.reading = reading
        self.context = context
        self.listed = run
        readThrough = watermark.readThrough
        self.day = day
        self.commands = commands
        self.summary = summary
        ledger = Self.ledger(day, of: reading, summary: summary, identities: &identities, context: context)
        identities.keep(day.entries.map { .place($0.place) })
        self.identities = identities
    }

    // MARK: - The page

    /// The page as of the read it was made from.
    func page() -> AgentSessionPage {
        page(standingAt: nil)
    }

    /// The page as it was last read, at a later moment `now` at which it could not be read again.
    func page(standingAt now: Date) -> AgentSessionPage {
        page(standingAt: .some(now))
    }

    private func page(standingAt now: Date?) -> AgentSessionPage {
        AgentSessionPage(
            id: id,
            header: header(standingAt: now),
            notReadAgain: now.map { Sentence.sessionNotReadAgain(lastRead: moment, now: $0, context: context).text },
            summary: Sentence.sessionSummary(summary, depth: .glance, context: context).map(AgentSessionSummary.init),
            notice: reading.connections.flatMap { Sentence.sessionNotice(day, source: $0, context: context)?.text },
            timeline: timeline(standingAt: now),
            ledger: ledger
        )
    }

    /// The name, the project and the state of the session's row in the list. A bot has no project.
    private func header(standingAt now: Date?) -> AgentSessionHeader {
        let isBot = listed.run.subject.kind == .bot
        let state = Sentence.agentState(listed.run, now: readThrough, context: context)
        return AgentSessionHeader(
            kind: isBot ? .bot : .agent,
            name: AgentWords(.agentName(listed.run, context: context)),
            project: isBot ? nil : AgentWords(.agentProject(listed.run, context: context)),
            state: AgentWords(now.map { .sessionState(state, asOf: moment, now: $0, context: context) } ?? state)
        )
    }

    // MARK: - The timeline

    /// The three lanes over the time the session's ledger covers, or `nil` where that time has no words, as when the
    /// clock was set back to before it began.
    private func timeline(standingAt now: Date?) -> AgentSessionTimeline? {
        let time = day.coverage.time
        let end = min(time.to ?? moment, moment)
        guard let caption = Sentence.timelineSpan(
            from: time.from, to: now.map { _ in end }, now: now ?? moment, context: context
        ), time.from <= end else { return nil }
        return AgentSessionTimeline(
            span: time.from ... end,
            endsNow: now == nil,
            caption: caption.text,
            commands: commandsLane,
            network: networkLane(standingAt: now),
            files: filesLane
        )
    }

    private var commandsLane: AgentSessionTimeline.Commands {
        guard let commands else { return .notWatched(Sentence.commandsNotWatched.text) }
        if let none = Sentence.noCommands(summary) {
            return .notWatched(none.text)
        }
        return .seen(
            commands.stretches.map { AgentSessionTimeline.Band(start: $0.start, end: $0.end, count: $0.count) },
            total: Sentence.sessionCommands(summary, context: context)?.text
        )
    }

    private func networkLane(standingAt now: Date?) -> AgentSessionTimeline.Network {
        guard reading.connections != nil else { return .notWatched(Sentence.connectionsNotWatched.text) }
        let traffic = SessionTraffic(reading.inputs, of: day)
        let marks = SessionMark.all(in: reading.inputs, of: day, isLastRead: now != nil, context: context)
        return .seen(
            traffic.slices.map(AgentSessionTimeline.Bar.init),
            of: AgentSessionTimeline.Measure(traffic.measure),
            marks: marks.map(AgentSessionTimeline.Mark.init),
            total: Sentence.sessionNetwork(summary, context: context)?.text
        )
    }

    private var filesLane: AgentSessionTimeline.Files {
        guard let files = reading.reads(in: day) else { return .notWatched(Sentence.filesNotWatched.text) }
        return .seen(
            files.reads.map { read in
                AgentSessionTimeline.Read(
                    time: read.time,
                    words: AgentWords(.sensitiveRead(read, depth: .detail, context: context))
                )
            },
            total: Sentence.sensitiveReads(files.total, context: context)?.text
        )
    }

    // MARK: - Who it talked to

    /// The rows, the fold and the lines under them, or `nil` where connections are not watched. With no connection, and
    /// where no place is kept, the lines stand in the rows' place: an empty card would say that the session connected
    /// nowhere.
    private static func ledger(
        _ day: LedgerDay,
        of reading: AgentSessionReading,
        summary: SessionSummary,
        identities: inout NetworkIdentities,
        context: SentenceContext
    ) -> AgentSessionLedger? {
        guard let source = reading.connections else { return nil }
        let caption = Sentence.sessionCaption(summary, context: context)?.text
        let notSeen = [Sentence.notSeenOfPlaces(day)].compactMap(\.self)
        if let none = Sentence.noConnections(day, source: source) {
            return AgentSessionLedger(caption: caption, rows: [], notes: [AgentWords(none)])
        }
        // The summary counts connections where no place is kept, and only there.
        if summary.connections != nil {
            let why = Sentence.placesNotKept(reading.unkeptPlaces, of: reading.session.subject, context: context)
            let recent = reading.isRecentInNetwork ? [Sentence.recentConnectionsInNetwork] : []
            let notes = [why] + recent + notSeen
            return AgentSessionLedger(caption: caption, rows: [], notes: notes.map(AgentWords.init))
        }
        let fold = SessionFold(day, context: context)
        let rows = fold.all.map { entry in
            AgentSessionRow(SessionPlaceRow(entry, context: context), id: identities.identity(of: .place(entry.place)))
        }
        return AgentSessionLedger(
            caption: caption,
            rows: rows,
            fold: fold.line.map { line in
                AgentSessionLedger.Fold(rows: Set(fold.folded.map { identities.identity(of: $0) }), words: line.text)
            },
            notes: (day.placesNotListed(context: context) + notSeen).map(AgentWords.init)
        )
    }
}

extension AgentSessionPageMaker: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    static let placeholder = "<session page maker>"
}
