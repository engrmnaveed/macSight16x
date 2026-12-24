// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Reads the day that Glance's agents are of and words them, off the main actor (docs/engineering/views.md §16.3).
///
/// The day is the Agents list's own (`AgentsSource`, `ListedDay`), so what Glance says of an agent is what the list
/// says. Every read is worded whole and keeps nothing: what one read leaves for the next is in the `Read` it gives.
struct GlanceActorsWording: Sendable {
    let source: AgentsSource
    let context: SentenceContext

    /// The places of a row, which are read only for the row that is open.
    struct Opened: Sendable, Equatable {
        let row: AgentRow.Identity
        let places: GlancePlaces
    }

    /// One read, and what the feed keeps of it once it is published.
    struct Read: Sendable {
        /// What stands under the strip, with no part open.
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
    /// `identities` are those of the read published last, so that a row of both reads is one row.
    @concurrent
    func read(
        at moment: Date,
        isOffline: Bool,
        opening row: AgentRow.Identity?,
        identities: AgentsIdentities
    ) async -> Read {
        await words(
            of: source.reading(moment), at: moment, isOffline: isOffline, opening: row, identities: identities
        )
    }

    /// A day that was read, as it is worded at a moment, which may be later than the one it was read at. It reads
    /// nothing.
    @concurrent
    func words(
        of reading: AgentsReading,
        at moment: Date,
        isOffline: Bool,
        opening row: AgentRow.Identity?,
        identities: AgentsIdentities
    ) async -> Read {
        var identities = identities
        let day = ListedDay(reading, at: moment)
        let header = GlanceActorsHeader(day, gaps: reading.inputs.compactMap(\.streamGap), at: moment)
        // Every agent has a number, also one that no row shows, so that one that comes into the rows is the same row.
        let numbers = day.runs.map { AgentRow.Identity(identities.number(of: $0.run.subject)) }
        identities.endRead()
        let actors = actors(day, numbers: numbers, isOffline: isOffline)
        var opened: Opened?
        if let row, case let .listed(list) = actors, list.rows.contains(where: { $0.id == row }),
           let place = numbers.firstIndex(of: row)
        {
            opened = Opened(row: row, places: places(of: day.runs[place], in: reading, at: moment))
        }
        return Read(actors: actors, opened: opened, header: header, identities: identities, day: reading)
    }

    /// What stands under the strip.
    private func actors(_ day: ListedDay, numbers: [AgentRow.Identity], isOffline: Bool) -> GlanceActors {
        if let notice = Self.notice(day) {
            return .unavailable(notice.text.text)
        }
        let runs = ActiveRuns(day, isOffline: isOffline, in: .glance, context: context)
        let numbered = Dictionary(
            zip(day.runs.map { AgentsIdentities.Key($0.run.subject) }, numbers), uniquingKeysWith: { first, _ in first }
        )
        let rows = runs.rows.compactMap { row in
            numbered[AgentsIdentities.Key(row.listed.run.subject)].map { GlanceActorRow(row, id: $0) }
        }
        let online = AlsoOnline(day.today, followsRows: !rows.isEmpty, isOffline: isOffline, context: context)
        let list = GlanceActorList(
            heading: Self.heading(of: day),
            rows: rows,
            more: runs.more?.text,
            online: online.map(GlanceOnline.init),
            notice: Sentence.connectionsBehind(day.today, context: context)?.text
        )
        // Said only where every connection is told of: a look can miss one.
        if !day.isOfLooks, day.runs.isEmpty, day.today.actors.isEmpty, list.notice == nil {
            return .empty(GlanceNotice.nothingYet.text.text)
        }
        return .listed(list)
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

    /// Why nothing can be listed, or `nil` where something can: the connections were never read. Then no agent is
    /// listed either, though its program may run, since nothing here could be said of it but that.
    private static func notice(_ day: ListedDay) -> GlanceNotice? {
        switch day.today.watermark?.connections {
        case .known: nil
        case .unknown(.notCovered): .notWatched
        case .unknown(.notReported), nil: .notVisibleYet
        }
    }

    /// The places a session reached the most, from its own ledger, as its page has them. What can be known of them is
    /// the reading's to say, and never the rows'.
    private func places(of run: ListedRun, in reading: AgentsReading, at moment: Date) -> GlancePlaces {
        let life = LedgerScope.Life(start: run.run.start)
        var ledger = DestinationLedger(start: reading.dayStart, scope: LedgerScope(run.run.subject, life: life))
        ledger.apply(reading.inputs)
        let day = ledger.day(at: moment)
        let subject = run.run.subject
        return GlancePlaces(TopPlaces(
            day,
            knowing: reading.knowledge(of: day),
            treatedAsBrowser: reading.isTreatedAsBrowser(subject) ? subject : nil,
            context: context
        ))
    }
}

private extension BurstGrouper.Input {
    var streamGap: StreamGap? {
        guard case let .gap(gap) = self else { return nil }
        return gap
    }
}
