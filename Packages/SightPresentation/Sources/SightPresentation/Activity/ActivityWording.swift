// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Groups the timeline's inputs and words its lines, off the main actor (views.md §12.3, §13.5, §13.8).
///
/// **Grouping.** One grouper for the feed's life: each read applies only the changes not applied before
/// (`BurstGrouper.apply`), then the watermark, and keeps the bursts that closed; the bursts still open come from the
/// grouper each time. The gaps of the connection stream among the inputs become lines of their own
/// (`ActivityGapLine`) once they have ended, each made once while its words read the same (`GapWords`).
///
/// **Wording, once per burst.** The bursts are split into runs that one line can never join across: a subject's bursts
/// (its actor and session) in the order of their first sightings, a run going on while a burst's first sighting is no
/// later than the latest activity of the run before it. `ConnectionTimeline` joins lines at 1× only within such a run,
/// so each run is worded alone and the lines are those of the whole day, in the same order (`ActivityFeedTests`).
///
/// **The minute tick re-words only what reads against the time** (binding 5 of views.md §12.3; decision #72). A burst
/// with a connection still open, not a first contact, reads "is talking to" or "was last seen … 4 min ago", which the
/// watermark decides (`readsAgainstTime`); every other line reads the same at any later moment. So each run is worded
/// in two parts: those bursts each alone, worded again whenever they change or the watermark moves; and the rest
/// together, worded again only when one of them changes. Such a burst is never joined into another's line, since
/// `ConnectionTimeline` joins only bursts that read "talked to", so the parts give the run's own lines. A line that
/// reads against the time keeps its place: its time is when its newest connection was first seen, which the clock does
/// not move. The cache holds the parts of the latest read, at each depth worded.
///
/// **The table at 4×** (B4; views.md §13.10). Every burst has its own line at 4× (§12.4), so each burst is a part of
/// its own, and its row (`ActivityTableRow`) is made from its line and its `ConnectionRow` once, then again only when
/// the burst's value changes, or, for a row that reads against the time, when the watermark moves: the same rule as a
/// line's. A burst has a row exactly where it has a 1× line, so the two depths show the same events.
///
/// **The detail strip** (views.md §13.11) is made with its row: the burst's own sentence at 1×, and `DetailFields`,
/// made with the start of the burst's own session when the source gives it (`ActivitySource.sessionStarts`). A row is
/// made again when the session its strip was made with changes too, as when a session's start arrives after its first
/// connections.
///
/// **Events that are not connections**, a session's start and the read of a thing a person keeps secret, stand among
/// the bursts' lines and rows by their time (`ActivityWording+Events.swift`; views.md §13.12, §13.13).
actor ActivityWording {
    let source: ActivitySource
    let context: SentenceContext
    private var grouper = BurstGrouper()
    private var applied = 0
    private var closed: [BurstID: Burst] = [:]
    private var watermark: Watermark?
    private var cache: [RunKey: WordedRun] = [:]
    private var gapLines: [StreamGap: ActivityGapLine] = [:]
    private var gapWords: GapWords?

    /// The identity each event that is not a connection was given, kept for the feed's life so that a selection can
    /// hold it, and the row each was made as (`ActivityWording+Events.swift`, views.md §13.12).
    var eventIdentities: [EventSlot: UInt64] = [:]
    var eventRows: [EventSlot: EventMade] = [:]

    /// One read: the timeline, and how many bursts and events were worded for it.
    struct Read: Sendable {
        let timeline: ActivityTimeline
        let worded: Int
        let eventsWorded: Int
    }

    /// What a gap line's words hang on besides the gap: the day they are read on, from which an earlier start's day is
    /// named ("yesterday"), and the formatter's time zone, calendar, locale and 12- or 24-hour clock, which follow the
    /// Mac's settings while Sight runs. While these stay the same, a gap's line is made once; when one changes, every
    /// gap's line is made again.
    struct GapWords: Hashable {
        let day: Date
        let timeZone: String
        let calendar: Calendar.Identifier
        let calendarTimeZone: String
        let locale: String
        let hourCycle: Locale.HourCycle

        init(at moment: Date, formatter: SightFormatter) {
            day = formatter.calendar.startOfDay(for: moment)
            timeZone = formatter.timeZone.identifier
            calendar = formatter.calendar.identifier
            calendarTimeZone = formatter.calendar.timeZone.identifier
            locale = formatter.locale.identifier
            hourCycle = formatter.locale.hourCycle
        }
    }

    /// A part of a run at a depth.
    struct RunKey: Hashable {
        let bursts: [BurstID]
        let depth: Depth
    }

    /// A part's lines, or at 4× its rows, as worded, with the bursts and the watermark they were worded from, and at 4×
    /// the start of each burst's own session the rows' detail strips were made with (none at any other depth).
    struct WordedRun {
        let bursts: [Burst]
        let watermark: Watermark
        let sessions: [SessionStart?]
        let lines: [ActivityLine]
        let rows: [ActivityTableRow]
    }

    /// A session as a burst's subject names it: its actor and its session's identifier.
    struct SessionKey: Hashable {
        let actor: ActorID
        let session: SessionID
    }

    init(source: ActivitySource, context: SentenceContext) {
        self.source = source
        self.context = context
    }

    /// The timeline at a moment, worded at a depth, with whether the Mac was offline then.
    func read(through moment: Date, depth: Depth, isOffline: Bool = false) -> Read {
        let (bursts, gaps) = group(source.inputs(moment))
        let watermark = watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        var lines: [ActivityLine] = []
        var rows: [ActivityTableRow] = []
        var worded = 0
        var kept: [RunKey: WordedRun] = [:]
        let runParts = Self.runs(of: bursts).flatMap(Self.parts)
        let parts = depth == .detail ? bursts.map { [$0] } : runParts
        // The sessions' starts, each a line at 1× and a row at 4×, where a row's detail strip reads them too.
        let startsGiven = depth == .inspect ? [] : source.sessionStarts(moment)
        let starts = depth == .detail ? Self.sessions(startsGiven) : [:]
        // The parts of every depth that are still current, so a depth not shown keeps what it worded.
        let current = Set(runParts.map { $0.map(\.id) }).union(bursts.map { [$0.id] })
        for (key, part) in cache where current.contains(key.bursts) && key.depth != depth {
            kept[key] = part
        }
        for part in parts {
            let key = RunKey(bursts: part.map(\.id), depth: depth)
            let sessions = depth == .detail ? part.map { Self.session(of: $0, in: starts) } : []
            if let cached = cache[key], cached.bursts == part, cached.sessions == sessions,
               cached.watermark == watermark || !part.contains(where: Self.readsAgainstTime)
            {
                lines += cached.lines
                rows += cached.rows
                kept[key] = cached
                continue
            }
            let made = word(part, at: watermark, depth: depth, sessions: sessions)
            worded += part.count
            kept[key] = made
            lines += made.lines
            rows += made.rows
        }
        cache = kept
        // The events that are not connections, lines at 1× and rows at 4×, each made once for both.
        let events = events(through: moment, depth: depth, starts: startsGiven)
        lines += events.lines
        rows += events.rows
        // Newest first; at one time, the line whose first burst opened last first, as `ConnectionTimeline` orders, and
        // an event, whose identity is above every burst's, before any connection.
        lines.sort { ($0.time, $0.id) > ($1.time, $1.id) }
        rows.sort { ($0.time, $0.id) > ($1.time, $1.id) }
        let timeline = ActivityTimeline(
            lines: lines,
            rows: rows,
            now: moment,
            depth: depth,
            gaps: gapLines(gaps, through: moment),
            isOffline: isOffline
        )
        return Read(timeline: timeline, worded: worded, eventsWorded: events.made)
    }

    /// A part worded at a depth: at 4× its rows, each with its detail strip made with the start of its burst's own
    /// session (`sessions`, one for each burst of the part), at any other depth its lines.
    private func word(
        _ part: [Burst],
        at watermark: Watermark,
        depth: Depth,
        sessions: [SessionStart?]
    ) -> WordedRun {
        let lines = ConnectionTimeline.lines(of: part, at: watermark, depth: depth, context: context)
        guard depth == .detail else {
            let made = lines.compactMap { Self.line($0, of: part) }
            return WordedRun(bursts: part, watermark: watermark, sessions: sessions, lines: made, rows: [])
        }
        let rows = lines.compactMap { line -> ActivityTableRow? in
            guard let first = line.bursts.min(), let place = part.firstIndex(where: { $0.id == first }) else {
                return nil
            }
            let session = sessions.indices.contains(place) ? sessions[place] : nil
            return ActivityTableRow(line, burst: part[place], session: session, at: watermark, context: context)
        }
        return WordedRun(bursts: part, watermark: watermark, sessions: sessions, lines: [], rows: rows)
    }

    /// The sessions' starts by the session each names, each session's in the order they began.
    static func sessions(_ starts: [SessionStart]) -> [SessionKey: [SessionStart]] {
        var sessions: [SessionKey: [SessionStart]] = [:]
        for start in starts {
            guard let session = start.subject.session else { continue }
            sessions[SessionKey(actor: start.subject.id, session: session), default: []].append(start)
        }
        return sessions.mapValues { $0.sorted { $0.start < $1.start } }
    }

    /// The start of a burst's own session in force at the burst: of the starts that name the burst's actor and its
    /// session, the latest that began at or before the burst's first sighting, never one that began after it (the
    /// lead's ruling F3); `nil` when the source gave none (a session that began before the day, or a subject with no
    /// session). `DetailFields` reads no other.
    static func session(of burst: Burst, in sessions: [SessionKey: [SessionStart]]) -> SessionStart? {
        guard let session = burst.subject.session else { return nil }
        let first = burst.firstSighting.time
        return sessions[SessionKey(actor: burst.subject.id, session: session)]?.last { $0.start <= first }
    }

    /// Whether a burst's line reads against the time: flowing, with a connection still open, and not a first contact,
    /// so it reads "is talking to" or "was last seen …" by the watermark (`ConnectionForm`). No other line reads the
    /// watermark.
    static func readsAgainstTime(_ burst: Burst) -> Bool {
        guard case .flowing = burst.line else { return false }
        return burst.connections > 0 && burst.openConnections > 0 && burst.firstContact.forActor != .known(true)
    }

    /// A run in its parts: the bursts that do not read against the time together, then each that does alone.
    static func parts(of run: [Burst]) -> [[Burst]] {
        let settled = run.filter { !readsAgainstTime($0) }
        return (settled.isEmpty ? [] : [settled]) + run.filter(readsAgainstTime).map { [$0] }
    }

    /// The lines of the gaps that ended by `moment`, newest first, each made once while its words would read the same
    /// (`GapWords`). A gap that ends after `moment` is not drawn yet: its line is worded in the past, and placed at its
    /// end, which would sit ahead of now.
    private func gapLines(_ gaps: [StreamGap], through moment: Date) -> [ActivityGapLine] {
        let words = GapWords(at: moment, formatter: context.formatter)
        let kept = words == gapWords ? gapLines : [:]
        var made: [StreamGap: ActivityGapLine] = [:]
        for gap in gaps where gap.to <= moment {
            made[gap] = kept[gap] ?? ActivityGapLine(
                from: gap.from, to: gap.to, reason: gap.reason, now: moment, formatter: context.formatter
            )
        }
        gapLines = made
        gapWords = words
        // Two gaps can have the same times and differ in their reason alone, which may give both the same words.
        return made.sorted { one, two in
            (one.value.time, one.value.from, one.value.text, one.key.reasonOrder)
                > (two.value.time, two.value.from, two.value.text, two.key.reasonOrder)
        }.map(\.value)
    }

    /// Applies the changes not applied yet, then the watermarks, and gives every burst in the order they opened, and
    /// the gaps of the connection stream among the inputs.
    private func group(_ inputs: [BurstGrouper.Input]) -> (bursts: [Burst], gaps: [StreamGap]) {
        var changes: [BurstGrouper.Input] = []
        var watermarks: [BurstGrouper.Input] = []
        var gaps: [StreamGap] = []
        for input in inputs {
            switch input {
            case let .watermark(mark):
                watermarks.append(input)
                watermark = mark
            case let .gap(gap):
                if gap.stream == .connections {
                    gaps.append(gap)
                }
                changes.append(input)
            case .connection:
                changes.append(input)
            case .lookedOnly:
                // The grouper passes over it, and a stretch seen at looks is no gap: the timeline has no line for it.
                break
            }
        }
        if changes.count < applied {
            grouper = BurstGrouper()
            closed = [:]
            applied = 0
        }
        for burst in grouper.apply(changes.dropFirst(applied) + watermarks) {
            closed[burst.id] = burst
        }
        applied = changes.count
        return ((Array(closed.values) + grouper.bursts).sorted { $0.id < $1.id }, gaps)
    }

    /// The runs one line can never join across: each subject's bursts by first sighting, a run going on while a burst
    /// was first seen no later than the latest activity of the run so far.
    static func runs(of bursts: [Burst]) -> [[Burst]] {
        struct Who: Hashable {
            let actor: ActorID
            let session: SessionID?
        }
        return runs(
            of: bursts,
            who: { Who(actor: $0.subject.id, session: $0.subject.session) },
            first: \.firstSighting.time,
            last: \.lastActivity,
            before: { ($0.firstSighting.time, $0.id) < ($1.firstSighting.time, $1.id) }
        )
    }

    /// The runs of items, by who they are, when each was first seen and last active, and their order at one time.
    ///
    /// `ConnectionTimeline` joins one subject's "talked to" bursts while each was first seen no later than the latest
    /// activity of those before it in the same order. A run here applies that rule to all of a subject's bursts, so
    /// its latest activity at each step is at least that of the "talked to" bursts alone: a burst those would join, a
    /// run joins too, and no joined line crosses two runs (`ActivityRunTests`).
    static func runs<Item, Who: Hashable>(
        of items: [Item],
        who: (Item) -> Who,
        first: (Item) -> Date,
        last: (Item) -> Date,
        before: (Item, Item) -> Bool
    ) -> [[Item]] {
        var byWho: [Who: [Item]] = [:]
        for item in items {
            byWho[who(item), default: []].append(item)
        }
        var runs: [[Item]] = []
        for group in byWho.values {
            var end = Date.distantPast
            var run: [Item] = []
            for item in group.sorted(by: before) {
                if !run.isEmpty, first(item) > end {
                    runs.append(run)
                    run = []
                }
                end = run.isEmpty ? last(item) : max(end, last(item))
                run.append(item)
            }
            if !run.isEmpty {
                runs.append(run)
            }
        }
        return runs
    }

    /// A worded line as the view draws it: its first burst is its identity, its subject's kind its mark, and its notice
    /// what its lead says and the chips filter by. Every line `ConnectionTimeline` makes has a burst behind it.
    static func line(_ line: ConnectionLine, of run: [Burst]) -> ActivityLine? {
        guard let first = line.bursts.min() else { return nil }
        let kind = run.first { $0.id == first }?.subject.kind ?? .notKnown
        return ActivityLine(
            id: ActivityLine.Identity(first.serial),
            actor: ActivityLine.Actor(kind),
            sentence: line.sentence,
            time: line.time,
            notice: line.notice
        )
    }
}
