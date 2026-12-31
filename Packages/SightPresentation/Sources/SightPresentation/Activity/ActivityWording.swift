// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI
import Synchronization

/// Words the lines of the day's timeline, off the main actor (views.md §12.3, §13.5, §13.8). What is kept of the day it
/// words, and how another book takes its place, is `ActivityWording+Day.swift`'s.
///
/// **Gaps.** The gaps of the connection stream become lines of their own (`ActivityGapLine`) once they have ended, each
/// made once while its words read the same (`GapWords`), but at 1× on a day of looks for the short ones, which part no
/// line and tell a person nothing (`ConnectionTimeline.gapsToTell`).
///
/// **Wording, once per burst.** The bursts are split into runs that one line can never join across: a subject's bursts
/// (its actor and session) in the order of their first sightings, a run going on while a burst's first sighting is no
/// later than the latest activity of the run before it. `ConnectionTimeline` joins lines at 1× only within such a run,
/// so each run is worded alone and the lines are those of the whole day, in the same order (`ActivityFeedTests`).
/// Bursts that share a line by the hour of the clock instead, as addresses with no name do, are parted first and by
/// that rule itself (`ConnectionTimeline.sharing`): each such line is a part of its own, and the runs are the rest's.
/// It is one row of the page while connections join it and leave it.
///
/// Both are `Connections`' work, in `ActivityWording+Connections.swift`.
///
/// **The Now page's lines** are taken from the same day, through the same words (`ActivityWording+Now.swift`).
///
/// **The hours of a long day** each have the programs of their lines in words, made again when one of an hour's lines
/// is another's (`ActivityWording+Lines.swift`). Whether a day is told by hour is chosen once for each time the page is
/// shown (`ActivityDayForms`).
///
/// **What the day's sources cover** (`TimelineCoverage`) gives the verb every line is worded with, so a part worded
/// with another is worded again.
///
/// **A browser's places** (`TimelineBrowsers`) are taken from its bursts before anything is worded, so no line, row,
/// strip or note has one, whenever it was seen.
///
/// **What the page says once** over its lines, or in their place, of what may have been missed (`TimelineSummary`) goes
/// by the rules of the destinations list, so that the two pages say one thing of one day.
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
/// made with the start of the burst's own session when the source gives it (`DayTelling.begun`). A row is made again
/// when the session its strip was made with changes too, as when a session's start arrives after its first
/// connections.
///
/// **Events that are not connections**, a session's start and the read of a thing a person keeps secret, stand among
/// the bursts' lines and rows by their time (`ActivityWording+Events.swift`; views.md §13.12, §13.13).
actor ActivityWording: DayKeeping {
    let source: DaySource
    let context: SentenceContext

    /// The reads of a thing a person keeps secret that had happened by a moment, or `nil` where nothing tells of them.
    let sensitiveReads: (@Sendable (Date) -> [SensitiveRead])?

    // The day as `DayKeeping` has it told (`ActivityWording+Day.swift`): which of the feed's days it is, where it
    // stands, its connections with what was worded of them, and all else that was told of its book.
    var day = 0
    var standing: DayStanding?
    var whole: Connections
    var book: Told? {
        didSet {
            if oldValue?.browsers != book?.browsers || oldValue?.start != book?.start {
                validity.invalidate()
                validity = PageValidity(source.browsers, book?.browsers.sessions ?? [])
            }
        }
    }

    /// The main actor checks this after wording, including a page reworded from an earlier read.
    final class PageValidity: Sendable {
        private let current = Mutex(true)
        private let day: BrowserSessions?
        private let masked: Set<SessionID>

        init(_ day: BrowserSessions? = nil, _ masked: Set<SessionID> = []) {
            self.day = day
            self.masked = masked
        }

        var isCurrent: Bool {
            current.withLock { $0 } && day?.ids.isSubset(of: masked) != false
        }

        func invalidate() {
            current.withLock { $0 = false }
        }
    }

    private(set) var validity = PageValidity()

    /// The connections since the person last looked at the Now page, while that page is in sight
    /// (`ActivityWording+Now.swift`).
    var sinceLook: ActivitySinceLook?
    var retiring: Task<Void, Never>?
    var allowance: (look: Date, budget: LookBudget)?

    // The lines of its gaps, with what their words hang on.
    var gapLines: [StreamGap: ActivityGapLine] = [:]
    var gapWords: GapWords?

    /// The identity each event that is not a connection was given, kept for as long as its book so that a selection can
    /// hold it, and the row each was made as (`ActivityWording+Events.swift`, views.md §13.12).
    var eventIdentities: [EventSlot: UInt64] = [:]
    var eventRows: [EventSlot: EventMade] = [:]

    /// How many identities were ever given to events: none is given twice, in any book.
    var eventsNumbered: UInt64 = 0

    /// The programs of the hours of a long day as worded last, by the hour's first moment.
    var hourPrograms: [Date: HourPrograms] = [:]

    /// How each day is told, by hour or not, and which showing of the page that was chosen for
    /// (`chooseForms(of:at:showing:)`): it stays while the page is shown.
    var forms = ActivityDayForms()
    var formsShowing = 0

    /// One read: the page, and how many bursts and events were worded for it.
    struct Read: Sendable {
        var validity: PageValidity?
        let page: ActivityPage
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

    /// What the whole of a read is worded with.
    struct Words {
        let watermark: Watermark
        let depth: Depth
        let verb: ConnectionVerb
    }

    /// A session as a burst's subject names it: its actor and its session's identifier.
    struct SessionKey: Hashable {
        let actor: ActorID
        let session: SessionID
    }

    init(
        source: DaySource,
        sensitiveReads: (@Sendable (Date) -> [SensitiveRead])? = nil,
        context: SentenceContext
    ) {
        self.source = source
        self.sensitiveReads = sensitiveReads
        self.context = context
        whole = Connections(context: context)
    }

    /// The page at a moment, worded at a depth, or `nil` when there is none to give: the read was told to stop, its
    /// source gave what it was not asked for, or its day is over.
    ///
    /// `isOffline` says whether the Mac was offline then. `showing` is another number each time the page is shown.
    /// `day` is which of the feed's days it is asked for, and `moved` is told of each part that came with more after
    /// it (`DayKeeping`).
    func read(
        at moment: Date,
        depth: Depth,
        isOffline: Bool = false,
        showing: Int = 1,
        of day: Int = 0,
        recording: RecordingNotice? = nil,
        reword: Bool = false,
        moved: @Sendable () async -> Void = {}
    ) async -> Read? {
        guard begin(day) else { return nil }
        let latest = reword && standing?.isWhole == true ? standing : await catchUp(at: moment, moved: moved)
        guard let standing = latest, let book else { return nil }
        if let closed = standing.closed {
            let page = recording.map { ActivityPage.unavailable($0.line) }
                ?? ActivityPage(LedgerNotice(closed, formatter: context.formatter))
            return Read(page: page, worded: 0, eventsWorded: 0)
        }
        return read(standing, of: book, depth: depth, showing: showing, status: (isOffline, recording))
    }

    /// The timeline of the book held, or that nothing was watching the day, where it has no line and no source.
    private func read(
        _ standing: DayStanding, of book: Told, depth: Depth, showing: Int, status: (Bool, RecordingNotice?)
    ) -> Read {
        let (isOffline, recording) = status
        let moment = standing.moment
        let bursts = book.browsers.withoutPlaces(whole.bursts)
        let words = book.words(at: moment, depth: depth)
        // The sessions' starts, each a line at 1× and a row at 4×, where a row's detail strip reads them too.
        let starts = depth == .inspect ? [] : standing.begun
        // The events that are not connections, lines at 1× and rows at 4×, each made once for both.
        let events = events(through: moment, depth: depth, starts: starts, verb: words.verb)
        let sessions = depth == .detail ? Self.sessions(starts) : [:]
        let worded = whole.word(bursts, gaps: book.gaps, with: words, sessions: sessions)
        let told = Self.newestFirst(worded.lines + events.lines)
        if depth == .glance {
            chooseForms(of: told, at: moment, showing: showing)
        }
        let summary = book.summary(standing, bursts: bursts, depth: depth, context: context)
        let timeline = ActivityTimeline(
            lines: told.map(\.line),
            rows: (worded.rows + events.rows).sorted { ($0.time, $0.id) > ($1.time, $1.id) },
            now: moment,
            depth: depth,
            gaps: gapLines(book.gaps, through: moment, with: words),
            nothing: recording == nil ? summary.nothing?.text : nil,
            notes: [recording?.line].compactMap(\.self) + summary.notes.map(\.text),
            covers: depth == .glance && standing.isOwnProcessesOnly ? .yourProcesses : nil,
            mayHaveMissed: recording != nil || !summary.isWhole,
            isOffline: isOffline,
            programs: depth == .glance ? programs(of: told, at: moment) : [:],
            forms: depth == .glance ? forms : ActivityDayForms()
        )
        if let recording, timeline.isEmpty {
            return Read(page: .unavailable(recording.line), worded: 0, eventsWorded: 0)
        }
        let isWatched = standing.existence != nil || !timeline.isEmpty
        return Read(
            validity: validity,
            page: isWatched ? .timeline(timeline) : ActivityPage(.notVisibleYet),
            worded: worded.count,
            eventsWorded: events.made
        )
    }

    /// Lines newest first; at one time, the line whose first burst opened last first, as `ConnectionTimeline` orders,
    /// and an event, whose identity is above every burst's, before any connection.
    static func newestFirst(_ lines: [ToldLine]) -> [ToldLine] {
        lines.sorted { ($0.line.time, $0.line.id) > ($1.line.time, $1.line.id) }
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
    func gapLines(_ gaps: [StreamGap], through moment: Date, with read: Words) -> [ActivityGapLine] {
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
}
