// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Reads the day that Glance's agents are of and words them, off the main actor (docs/engineering/views.md §16.3).
///
/// The day is the Agents list's own (`AgentsSource`, `ActorsDay`), so what Glance says of an agent is what the list
/// says. Every read is worded whole and keeps nothing: what one read leaves for the next is in the `Read` it gives.
struct GlanceActorsWording: Sendable {
    let source: AgentsSource
    let context: SentenceContext
    var recording: RecordingNotice?

    /// The places of a row, which are read only for the row that is open.
    struct Opened: Sendable, Equatable {
        let row: AgentRow.Identity
        let places: GlancePlaces
    }

    /// One read, and what the feed keeps of it once it is published.
    struct Read: Sendable {
        /// What stands under the strip, with no part open.
        let edition: BrowserSessions.Edition
        let actors: GlanceActors
        /// The places of the row asked for, or `nil` when none was, or when it is not listed any more.
        let opened: Opened?
        /// What the header says of the day.
        let header: GlanceActorsHeader
        /// The number of every agent and bot listed.
        let identities: AgentsIdentities
        /// The day as it was read, for the feed to word again once it is too old to be shown as it was.
        let day: AgentsReading
    }

    /// The day at a moment, with whether the Mac is offline then, and the places of the row to open, if there is one.
    /// `identities` are those of the read published last, so that a row of both reads is one row. It is `nil` where the
    /// day could not be read.
    @concurrent
    func read(
        at moment: Date,
        isOffline: Bool,
        opening row: AgentRow.Identity?,
        identities: AgentsIdentities
    ) async -> Read? {
        guard let answer = await source.reading(moment) else { return nil }
        return await words(of: answer, at: moment, isOffline: isOffline, opening: row, identities: identities)
    }

    /// A day that was read, as it is worded at a moment, which may be later than the one it was read at. It reads
    /// nothing.
    @concurrent
    func words(
        of answer: (day: AgentsReading, edition: BrowserSessions.Edition),
        at moment: Date,
        isOffline: Bool,
        opening row: AgentRow.Identity?,
        identities: AgentsIdentities
    ) async -> Read {
        let reading = recording == nil ? answer.day : answer.day.runsOnly
        let day = ActorsDay(reading, at: moment, identities: identities)
        let actors = actors(day, isOffline: isOffline)
        var opened: Opened?
        if recording == nil, let row, case let .listed(list) = actors, list.rows.contains(where: { $0.id == row }),
           let run = day.run(row)
        {
            opened = Opened(row: row, places: places(of: run, in: reading, at: moment))
        }
        return Read(
            edition: answer.edition, actors: actors, opened: opened, header: day.header,
            identities: day.identities, day: reading
        )
    }

    /// What stands under the strip.
    private func actors(_ day: ActorsDay, isOffline: Bool) -> GlanceActors {
        if recording == nil, let notice = day.notice {
            return .unavailable(notice.text.text)
        }
        let runs = day.rows(in: .glance, isOffline: isOffline, context: context)
        let rows = runs.rows.compactMap { row in
            day.number(of: row.listed).map { GlanceActorRow(row, id: $0) }
        }
        let line = day.line(listsRows: !rows.isEmpty, context)
        if let recording {
            return .listed(GlanceActorList(
                heading: Self.heading(of: day.listed), rows: rows,
                notice: recording.underRows(day.goingOn, context.formatter)
            ))
        }
        if day.hasNothingYet, line == nil {
            return .empty(GlanceNotice.nothingYet.text.text)
        }
        let today = day.listed.today
        let online = AlsoOnline(today, followsRows: !rows.isEmpty, isOffline: isOffline, context: context)
        return .listed(GlanceActorList(
            heading: Self.heading(of: day.listed),
            rows: rows,
            more: runs.more?.text,
            online: online.map(GlanceOnline.init),
            notice: line?.text
        ))
    }

    /// What stands over the rows. It says "now" only where the line under them does not say that the connections were
    /// read less far than that: an agent that is listed there may have quit since.
    private static func heading(of day: ListedDay) -> GlanceActorsHeading {
        switch (day.isOfLooks, day.isBehind) {
        case (true, false): .runningNow
        case (true, true): .running
        case (false, false): .activeNow
        case (false, true): .active
        }
    }

    /// The places a session reached the most, from its own ledger, as its page has them. What can be known of them is
    /// the reading's to say, and never the rows'.
    private func places(of run: ListedRun, in reading: AgentsReading, at moment: Date) -> GlancePlaces {
        let subject = run.run.subject
        let life = LedgerScope.Life(start: run.run.start)
        var ledger = DestinationLedger(start: reading.dayStart, scope: LedgerScope(subject, life: life))
        ledger.hasUnreadable = reading.ledger.hasUnreadable
        ledger.apply(reading.ledger.inputs(of: subject))
        let day = ledger.day(at: moment)
        return GlancePlaces(TopPlaces(
            day,
            knowing: reading.knowledge(of: day),
            treatedAsBrowser: reading.isTreatedAsBrowser(subject) ? subject : nil,
            context: context
        ))
    }
}
