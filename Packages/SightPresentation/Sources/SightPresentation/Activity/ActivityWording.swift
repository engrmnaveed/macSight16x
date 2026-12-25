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
/// (`ActivityGapLine`) once they have ended, each made once while its words read the same (`GapWords`), but at 1× on a
/// day of looks for the short ones, which part no line and tell a person nothing (`ConnectionTimeline.gapsToTell`).
///
/// **Wording, once per burst.** The bursts are split into runs that one line can never join across: a subject's bursts
/// (its actor and session) in the order of their first sightings, a run going on while a burst's first sighting is no
/// later than the latest activity of the run before it. `ConnectionTimeline` joins lines at 1× only within such a run,
/// so each run is worded alone and the lines are those of the whole day, in the same order (`ActivityFeedTests`).
/// Bursts that share a line by the hour of the clock instead, as addresses with no name do, are parted first and by
/// that rule itself (`ConnectionTimeline.sharing`): each such line is a part of its own, and the runs are the rest's.
/// It is one row of the page while connections join it and leave it (`ActivityWording+Lines.swift`).
///
/// **The hours of a long day** each have the programs of their lines in words, made again when one of an hour's lines
/// is another's (`ActivityWording+Lines.swift`). Whether a day is told by hour is chosen once for each time the page is
/// shown (`ActivityDayForms`).
///
/// **What the day's sources cover** (`TimelineCoverage`) is added up as the changes come. It gives the verb every line
/// is worded with, so a part worded with another is worded again, and what the page says once over its lines at 1×.
///
/// **A browser's places** (`TimelineBrowsers`) are taken from its bursts before anything is worded, so no line, row,
/// strip or note has one, whenever it was seen.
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
    /// What the sources of the connections applied cover.
    private var coverage = TimelineCoverage()
    /// The programs among them that Sight knows to be browsers.
    private var browsers = TimelineBrowsers()
    private var watermark: Watermark?
    private var cache: [RunKey: WordedRun] = [:]
    private var gapLines: [StreamGap: ActivityGapLine] = [:]
    private var gapWords: GapWords?

    /// The identity each event that is not a connection was given, kept for the feed's life so that a selection can
    /// hold it, and the row each was made as (`ActivityWording+Events.swift`, views.md §13.12).
    var eventIdentities: [EventSlot: UInt64] = [:]
    var eventRows: [EventSlot: EventMade] = [:]

    /// The row each line that several connections share is, while the line is there, and how many rows were ever given:
    /// see `keepRows(of:)`.
    var sharedRows: [SharedLine.Key: ActivityLine.Identity] = [:]
    var sharedRowsGiven: UInt64 = 0

    /// The programs of the hours of a long day as worded last, by the hour's first moment.
    var hourPrograms: [Date: HourPrograms] = [:]

    /// How each day is told, by hour or not, and which showing of the page that was chosen for
    /// (`chooseForms(of:at:showing:)`): it stays while the page is shown.
    var forms = ActivityDayForms()
    var formsShowing = 0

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

    /// What the inputs of a read come to: every burst in the order they opened, the gaps of the connection stream, and
    /// what the day's sources cover.
    struct Day {
        let bursts: [Burst]
        let gaps: [StreamGap]
        let coverage: TimelineCoverage

        /// Whether something can have happened by `moment` and be missing: by what the day's sources cover, or since a
        /// gap has begun, though it has a line only once it has ended.
        func mayHaveMissed(by moment: Date) -> Bool {
            coverage.mayHaveMissed || gaps.contains { $0.from <= moment }
        }
    }

    /// What the whole of a read is worded with.
    struct Words {
        let watermark: Watermark
        let depth: Depth
        let verb: ConnectionVerb
    }

    /// Bursts that are worded together, and the row of the page they are where they share one line at 1×.
    struct Part: Equatable {
        let bursts: [Burst]
        let row: ActivityLine.Identity?

        init(_ bursts: [Burst], row: ActivityLine.Identity? = nil) {
            self.bursts = bursts
            self.row = row
        }
    }

    /// A part's lines, or at 4× its rows, as worded, with the part and the words of the read they were made in, and at
    /// 4× the start of each burst's own session the rows' detail strips were made with (none at any other depth).
    struct WordedRun {
        let part: Part
        let words: Words
        let sessions: [SessionStart?]
        let lines: [ToldLine]
        let rows: [ActivityTableRow]

        /// Whether the lines still read right for a part in another read at the same depth: the same bursts and
        /// sessions, by the same verb, and nothing that reads against the time unless the watermark is the same.
        func isCurrent(for part: Part, sessions: [SessionStart?], words: Words) -> Bool {
            self.part == part && self.sessions == sessions && self.words.verb == words.verb
                && (self.words.watermark == words.watermark
                    || !part.bursts.contains(where: ActivityWording.readsAgainstTime))
        }
    }

    /// The parts of a read as worded, and how many bursts were worded for it.
    struct Worded {
        var lines: [ToldLine] = []
        var rows: [ActivityTableRow] = []
        var count = 0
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

    /// The timeline at a moment, worded at a depth, with whether the Mac was offline then. `showing` is another number
    /// each time the page is shown.
    func read(through moment: Date, depth: Depth, isOffline: Bool, showing: Int) -> Read {
        let day = group(source.inputs(moment))
        let watermark = watermark
            ?? Watermark(connections: .unknown(.notReported), processes: .unknown(.notReported), now: moment)
        let words = Words(watermark: watermark, depth: depth, verb: day.coverage.verb)
        // The sessions' starts, each a line at 1× and a row at 4×, where a row's detail strip reads them too.
        let starts = depth == .inspect ? [] : source.sessionStarts(moment)
        // The events that are not connections, lines at 1× and rows at 4×, each made once for both.
        let events = events(through: moment, depth: depth, starts: starts, verb: words.verb)
        let worded = word(day, with: words, sessions: depth == .detail ? Self.sessions(starts) : [:])
        // Newest first; at one time, the line whose first burst opened last first, as `ConnectionTimeline` orders, and
        // an event, whose identity is above every burst's, before any connection.
        let told = (worded.lines + events.lines).sorted { ($0.line.time, $0.line.id) > ($1.line.time, $1.line.id) }
        if depth == .glance {
            chooseForms(of: told, at: moment, showing: showing)
        }
        let timeline = ActivityTimeline(
            lines: told.map(\.line),
            rows: (worded.rows + events.rows).sorted { ($0.time, $0.id) > ($1.time, $1.id) },
            now: moment,
            depth: depth,
            gaps: gapLines(day.gaps, through: moment, with: words),
            notes: depth == .glance ? day.coverage.notes(of: day.bursts, context: context) : [],
            covers: depth == .glance && source.isOwnProcessesOnly ? .yourProcesses : nil,
            mayHaveMissed: day.mayHaveMissed(by: moment),
            isOffline: isOffline,
            programs: depth == .glance ? programs(of: told, at: moment) : [:],
            forms: depth == .glance ? forms : ActivityDayForms()
        )
        return Read(timeline: timeline, worded: worded.count, eventsWorded: events.made)
    }

    /// The day's connections worded, each part once and again only when it can read otherwise. `sessions` are the
    /// sessions' starts that the rows' detail strips read at 4×.
    private func word(_ day: Day, with words: Words, sessions: [SessionKey: [SessionStart]]) -> Worded {
        let depth = words.depth
        let shared = ConnectionTimeline.sharing(
            day.bursts, at: words.watermark, context: context, verb: words.verb, gaps: day.gaps
        )
        keepRows(of: shared.lines)
        // Past 1× each connection has a line of its own, so none of them is the row the line at 1× is.
        let runParts = shared.lines.map { Part($0.bursts, row: depth == .glance ? sharedRows[$0.key] : nil) }
            + Self.runs(of: shared.rest).flatMap(Self.parts).map { Part($0) }
        // The parts of every depth that are still parts, so a depth not shown keeps what it worded.
        let current = Set(runParts.map { $0.bursts.map(\.id) }).union(day.bursts.map { [$0.id] })
        var kept = cache.filter { current.contains($0.key.bursts) && $0.key.depth != depth }
        var worded = Worded()
        for part in depth == .detail ? day.bursts.map({ Part([$0]) }) : runParts {
            let key = RunKey(bursts: part.bursts.map(\.id), depth: depth)
            let starts = depth == .detail ? part.bursts.map { Self.session(of: $0, in: sessions) } : []
            let made: WordedRun
            if let cached = cache[key], cached.isCurrent(for: part, sessions: starts, words: words) {
                made = cached
            } else {
                made = word(part, with: words, sessions: starts)
                worded.count += part.bursts.count
            }
            kept[key] = made
            worded.lines += made.lines
            worded.rows += made.rows
        }
        cache = kept
        return worded
    }

    /// A part worded at a depth: at 4× its rows, each with its detail strip made with the start of its burst's own
    /// session (`sessions`, one for each burst of the part), at any other depth its lines.
    private func word(_ part: Part, with words: Words, sessions: [SessionStart?]) -> WordedRun {
        let bursts = part.bursts
        let lines = ConnectionTimeline.lines(
            of: bursts, at: words.watermark, depth: words.depth, context: context, verb: words.verb
        )
        guard words.depth == .detail else {
            let made = lines.compactMap { ToldLine($0, of: part) }
            return WordedRun(part: part, words: words, sessions: sessions, lines: made, rows: [])
        }
        let rows = lines.compactMap { line -> ActivityTableRow? in
            guard let first = line.bursts.min(), let place = bursts.firstIndex(where: { $0.id == first }) else {
                return nil
            }
            let session = sessions.indices.contains(place) ? sessions[place] : nil
            return ActivityTableRow(
                line, burst: bursts[place], session: session, at: words.watermark, context: context
            )
        }
        return WordedRun(part: part, words: words, sessions: sessions, lines: [], rows: rows)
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

    /// The lines of the gaps that ended by `moment`, newest first, each made once while its words would read the same
    /// (`GapWords`). A gap that ends after `moment` is not drawn yet: its line is worded in the past, and placed at its
    /// end, which would sit ahead of now. At 1× only those that tell a person something have a line
    /// (the rule is `ConnectionTimeline.gapsToTell`).
    private func gapLines(_ gaps: [StreamGap], through moment: Date, with read: Words) -> [ActivityGapLine] {
        let told = read.depth == .glance ? ConnectionTimeline.gapsToTell(gaps, verb: read.verb) : gaps
        let words = GapWords(at: moment, formatter: context.formatter)
        let kept = words == gapWords ? gapLines : [:]
        var made: [StreamGap: ActivityGapLine] = [:]
        for gap in told where gap.to <= moment {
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

    /// Applies the changes not applied yet, then the watermarks, and gives what the inputs come to.
    private func group(_ inputs: [BurstGrouper.Input]) -> Day {
        var changes: [BurstGrouper.Input] = []
        var watermarks: [BurstGrouper.Input] = []
        var gaps: [StreamGap] = []
        var looks: [LookedOnly] = []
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
            case let .lookedOnly(stretch):
                // The grouper passes over it, and a stretch seen at looks is no gap: the timeline has no line for it.
                looks.append(stretch)
            }
        }
        if changes.count < applied {
            grouper = BurstGrouper()
            closed = [:]
            coverage = TimelineCoverage()
            browsers = TimelineBrowsers()
            applied = 0
        }
        let fresh = changes.dropFirst(applied)
        for burst in grouper.apply(fresh + watermarks) {
            closed[burst.id] = burst
        }
        for case let .connection(connection) in fresh {
            coverage.count(connection)
            browsers.count(connection)
        }
        applied = changes.count
        // The stretches are given whole each time, so they are counted afresh.
        var covered = coverage
        for stretch in looks {
            covered.count(stretch)
        }
        let bursts = browsers.withoutPlaces(Array(closed.values) + grouper.bursts)
        return Day(
            bursts: bursts.sorted { $0.id < $1.id },
            gaps: gaps,
            coverage: covered
        )
    }
}
