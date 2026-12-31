// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Reads the day that the Now page is of and words it, off the main actor (docs/engineering/views.md §16.5).
///
/// The agents are the Agents list's own day, by the one step that Glance takes too (`AgentsSource`, `ActorsDay`), and
/// the lines are Activity's, worded where Activity's own are (`ActivityFeed.newestLines`). Both are read at one moment,
/// so the rows, the lines, the status and the line under them are of one moment.
struct NowWording: Sendable {
    let source: NowFeed.Source
    var recording: RecordingNotice?

    /// One read, and what the feed keeps of it once it is published.
    struct Read: Sendable {
        let edition: BrowserSessions.Edition
        let budget: LookBudget
        /// What stands between the status and the vitals.
        let content: NowPage.Content
        /// What the status says of the day, or `nil` where its lines could not be told: the page then shows no agent,
        /// so the status counts none, as after a read that did not answer.
        let header: GlanceActorsHeader?
        /// When something worth a look last happened, by the newest line of the whole day that says so.
        let newestNotable: Date?
        /// The number of every agent and bot listed.
        let identities: AgentsIdentities
        /// How far the connections were read that a person sees here, or why the page shows none: then it is no look.
        let shownThrough: Observed<Date>
        /// The moment it was read at.
        let moment: Date
        /// The day as it was read, for the feed to word again once it is too old to be shown as it was.
        let day: AgentsReading
        let activity: NowActivity?
    }

    /// What a read has from the page: whether the Mac is offline, the numbers of the rows of the read published last,
    /// so that a row of both is one row, and when the person last looked.
    struct Given: Sendable {
        let isOffline: Bool
        let identities: AgentsIdentities
        let lastLook: Date?
        let budget: LookBudget
    }

    /// The day at a moment, or `nil` where who runs could not be read.
    @concurrent
    func read(
        at moment: Date, _ given: Given, answered: @Sendable (Read) -> Void = { _ in }
    ) async -> Read? {
        // The agents first: a line has no place of a session that their day treats as a browser's.
        let browsers = source.activity.browsers ?? source.agents.browsers
        let start = browsers.edition.day
        guard let (day, _) = await source.agents.reading(moment),
              browsers.include(day.ledger.browsers, of: start) else { return nil }
        let edition = browsers.edition
        guard start == edition.day else { return nil }
        if recording != nil {
            return words(of: day.runsOnly, nil, at: moment, given, edition)
        }
        answered(words(of: day, .tooMuch(at: moment), at: moment, given, edition))
        guard !Task.isCancelled, browsers.edition.day == start else { return nil }
        let activity = await source.activity.newestLines(
            through: moment, lastLook: given.lastLook, agents: day.ledger, since: source.sinceLook,
            budget: given.budget, browserDay: start
        )
        guard !Task.isCancelled, browsers.edition.day == start else { return nil }
        return words(of: day, activity, at: moment, given, activity?.validity ?? edition)
    }

    /// A read worded again at a later moment, as a day that was read less far than that. It reads nothing.
    @concurrent
    func words(again read: Read, at moment: Date, _ given: Given) async -> Read {
        words(of: read.day, read.activity, at: moment, given, read.edition)
    }

    func words(
        of reading: AgentsReading,
        _ activity: NowActivity?,
        at moment: Date,
        _ given: Given, _ edition: BrowserSessions.Edition
    ) -> Read {
        let reading = reading.masked(with: edition)
        let day = ActorsDay(reading, at: moment, identities: given.identities)
        // A line's time is shown against the moment of the page, and one of the day before is none of today's.
        let lines = activity?.lines?.asOf(moment, calendar: source.context.formatter.calendar)
        let through = activity?.connectionsReadThrough ?? .unknown(.notReported)
        // Where the agents' day says itself why its connections cannot be shown, in their place or in the line under
        // the agents, that is what the page and the status go by.
        let untold = day.notice == nil && day.listed.closed == nil ? activity?.notice : nil
        return Read(
            edition: edition, budget: given.budget,
            content: untold.map { .unavailable($0.inOneLine) }
                ?? content(day, lines: lines, looking: activity?.looking, isOffline: given.isOffline),
            header: untold == nil && recording == nil ? day.header : nil,
            newestNotable: activity?.newestNotable,
            identities: day.identities,
            shownThrough: day.notice == nil ? through : .unknown(.notReported),
            moment: moment,
            day: reading,
            activity: activity
        )
    }

    private func content(
        _ day: ActorsDay,
        lines: NowLines?,
        looking: Sentence?,
        isOffline: Bool
    ) -> NowPage.Content {
        if recording == nil, let notice = day.notice {
            return .unavailable(notice.text.text)
        }
        let runs = day.rows(in: .window, isOffline: isOffline, context: source.context)
        let rows = runs.rows.compactMap { row in
            day.number(of: row.listed).map { NowActorRow(row, id: $0) }
        }
        let line = day.line(listsRows: !rows.isEmpty, source.context)
        if let recording {
            return .listed(NowDay(
                actors: NowActorList(heading: Self.heading(of: day.listed), rows: rows, more: nil),
                lines: nil, notice: recording.underRows(day.goingOn, source.context.formatter)
            ))
        }
        // A session that began and ended with nothing online has a line, and then something did happen.
        if day.hasNothingYet, line == nil, lines == nil {
            return .empty(GlanceNotice.nothingYet.text.text)
        }
        // That Sight only looks is said of the lines, so with none it is not said.
        let notice = Sentence.nowNotice(line, looking: lines == nil ? nil : looking)
        return .listed(NowDay(
            actors: NowActorList(heading: Self.heading(of: day.listed), rows: rows, more: runs.more?.text),
            lines: lines,
            notice: notice?.text
        ))
    }

    /// What stands over the rows, by the rule of Glance's heading: it says "now" only where the line under them does
    /// not say that the connections were read less far than that.
    private static func heading(of day: ListedDay) -> NowActorsHeading {
        switch (day.isOfLooks, day.isBehind) {
        case (true, false): .runningNow
        case (true, true): .running
        case (false, false): .workingNow
        case (false, true): .working
        }
    }
}
