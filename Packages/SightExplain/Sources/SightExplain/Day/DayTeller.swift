// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet

/// What one book of a stored day has told, and how it goes on: it takes the parts of the day as the store gives them
/// (`FlowDayPart`) and gives the inputs the pages are made from, in the order the pages need them, each change once
/// (`LedgerInputs`).
///
/// **A connection is told of twice.** First as it was first seen, at its place in time, and then as it stands, at its
/// latest sighting or its end. A day that is told at once then reads as one that was told minute by minute, but for
/// what was known only after it was told (store.md §15.12).
///
/// **In order, and never past what was read.** The store gives connections by when they were first seen, or by when
/// they changed, and the pages want them by their latest moment. So a connection waits here until everything before
/// that moment is known: until the parts have come past it, and the day was read through it.
///
/// **Nothing can be taken back.** When the store no longer has what was told, `take(_:)` gives `nil`, and the day is to
/// be told again from its start, by another teller. That is so when a run, a gap or a connection has other times than
/// it was told of with, when something new lies before what was told, when one that was told whole has changed, when a
/// run or a connection that was told as going on was over before the day, and when where a connection went was told of
/// and may not be any more.
///
/// Every time in here is the store's, as it is stored. What is told has the times of the Mac's clock (`DayClock`).
struct DayTeller {
    /// Something the store gave, for one book.
    struct Part {
        let frame: FlowDayFrame

        /// The connections, or `nil` where they must not be read.
        var connections: Connections?
    }

    /// The connections of a part.
    struct Connections {
        let page: FlowPage
        /// How far they were read before this part, and are with it.
        let from: FlowDayPosition?
        let to: FlowDayPosition
        let hasMore: Bool
    }

    /// What a part has to tell.
    struct Told {
        /// The inputs in order, the watermark last.
        let inputs: [BurstGrouper.Input]

        /// Whether there is anything in them but how far the day was read.
        let isMore: Bool
    }

    /// A connection that is open, or was not told of whole.
    fileprivate struct Followed {
        var stored: StoredConnection
        /// Whether its first sighting was told.
        var hasBegun = false
        /// The revision and the moment it was last told with as it stood.
        var told: (revision: Int64, moment: Date)?
        /// Whether it was told with its end.
        var isDone = false
    }

    private let book: DayBook
    private let names: DayNames

    /// The moment everything was told up to, or `nil` when nothing was.
    private var reached: Date?
    private var followed: [ConnectionID: Followed] = [:]
    /// The connections that were told whole and may come again with a first sighting that is not before `reached`.
    private var done: [ConnectionID: Date] = [:]
    /// The connections that no page can say.
    private var refused: Set<ConnectionID> = []
    /// Those that the parts read by first sighting gave with a change that comes again among the changes.
    private var readAhead: [ConnectionID: Int64] = [:]
    private var runs: [FlowRunID: FlowRunRecord] = [:]
    private var gaps: [DayGaps.Key: StreamGap] = [:]
    private var stretches: [FlowRunID: LookedOnly] = [:]
    /// How many connections the store could not read.
    private var unreadRows = 0
    /// How many runs and gaps it could not read, in the latest part.
    private var unreadFrame = 0
    /// The identifier that the store gave each app of the day's connections, by where its bundle is.
    private(set) var apps: [ActorKey: ActorID] = [:]

    /// Makes one for a book that has told nothing.
    init(book: DayBook, names: DayNames) {
        self.book = book
        self.names = names
    }

    /// How many connections, runs and gaps are not told of because they could not be read. A connection that could not
    /// be read and has changed since may be counted twice.
    var unreadable: Int {
        unreadRows + refused.count + unreadFrame
    }

    /// How many connections there is room for among those it follows, and how many it follows.
    var room: (has: Int, uses: Int) {
        (followed.capacity, followed.count)
    }

    var retainedBytes: Int {
        let records = followed.capacity * 4096 + apps.capacity * 1024
        let counts = done.capacity + refused.capacity + readAhead.capacity + gaps.capacity
        return records + counts * 256 + (runs.capacity + stretches.capacity) * 1024
    }

    /// The watermark that says how far the day was told, at a moment of the Mac's clock.
    func watermark(at now: Date) -> BurstGrouper.Input {
        .watermark(Watermark(
            connections: reached.map { .known(book.clock.shown($0)) } ?? .unknown(.notReported),
            // The store does not keep how far the processes were read.
            processes: .unknown(.notReported),
            now: now
        ))
    }

    /// Takes a part and gives what it has to tell, or `nil` when what was told no longer holds.
    mutating func take(_ part: Part, at now: Date) -> Told? {
        let gaps = DayGaps(of: part.frame, midnight: book.clock.stored(book.midnight))
        let named = part.connections.map { Array($0.page.runs.values) } ?? []
        guard learn(part.frame.runs + named), hasStretches(part.frame), agrees(gaps),
              part.connections.map({ receive($0) }) ?? true
        else {
            return nil
        }
        unreadFrame = part.frame.unreadable
        let through = part.frame.connectionsReadThrough
        let reach = Reach(part.connections, through: through)
        var inputs = stretchInputs(part.frame) + gapInputs(gaps, within: reach)
        guard let connections = connectionInputs(in: part.frame, gaps, within: reach) else { return nil }
        inputs += connections
        inputs = Self.inOrder(inputs)
        // Without its connections, the day was not read at all.
        let told = inputs.last?.moment.map(book.clock.stored)
        if part.connections != nil,
           let latest = [reached, told, reach.isWhole ? through : nil].compactMap(\.self).max()
        {
            reached = latest
            done = done.filter { $0.value >= latest }
        }
        // A part is told of whole but for the few that are open, and this telling is kept for as long as the page is
        // there.
        followed.giveBackRoom()
        return Told(inputs: inputs + [watermark(at: now)], isMore: !inputs.isEmpty)
    }

    /// Inputs in the pages' order, those that say nothing of the connections' time first.
    private static func inOrder(_ inputs: [BurstGrouper.Input]) -> [BurstGrouper.Input] {
        let arrivals = inputs.indices.compactMap { BurstGrouper.Arrival(inputs[$0], at: $0) }
        return inputs.filter { $0.moment == nil }
            + arrivals.sorted { $0.comesBefore($1) }.map { inputs[$0.offset] }
    }
}

// MARK: - What the store has now

private extension DayTeller {
    /// Learns how runs stand, and says whether each began when it did before.
    mutating func learn(_ records: [FlowRunRecord]) -> Bool {
        for record in records {
            if let known = runs[record.id], known.run.started != record.run.started {
                return false
            }
            runs[record.id] = record
        }
        return true
    }

    /// Whether the day still has every run whose looks were told. One that has no end yet is told as going on, and the
    /// store learns of an end late: it can turn out to have been over before the day.
    func hasStretches(_ frame: FlowDayFrame) -> Bool {
        Set(frame.runs.map(\.id)).isSuperset(of: stretches.keys)
    }

    /// Whether every gap in the connections that was told is still there as it was, and none has come before what was
    /// told. A gap in the processes takes nothing back.
    func agrees(_ now: DayGaps) -> Bool {
        gaps.allSatisfy { key, gap in key.stream == .processes || now.all[key] == gap }
            && now.all.allSatisfy { key, gap in
                key.stream == .processes || gaps[key] != nil || reached.map { gap.from >= $0 } ?? true
            }
    }

    /// Takes in a page, and says whether what was told still holds.
    mutating func receive(_ part: Connections) -> Bool {
        unreadRows += part.page.unreadable
        guard case .changed? = part.from else {
            for record in part.page.records {
                let id = record.facts.connection
                if record.revision > part.to.revision {
                    readAhead[id] = record.revision
                }
                guard receive(record) else { return false }
            }
            return true
        }
        for record in part.page.records where readAhead[record.facts.connection] != record.revision {
            guard receive(record) else { return false }
        }
        if !part.hasMore {
            readAhead = [:]
        }
        return true
    }

    /// Takes in a connection, and says whether what was told of it still holds.
    mutating func receive(_ record: FlowRecord) -> Bool {
        let facts = record.facts
        let id = facts.connection
        let actor = record.attribution.actor.key
        if actor.kind == .appBundle {
            apps[actor] = record.actorID
        }
        guard !refused.contains(id) else { return true }
        let known = followed[id]
        // It was told whole, and has changed since.
        guard known != nil || done[id] == nil else { return false }
        // It was over before the day. If it was told of as open, that has to go.
        guard isOfDay(facts) else { return followed.removeValue(forKey: id)?.hasBegun != true }
        if let known, known.hasBegun {
            guard facts.firstSeen == known.stored.facts.firstSeen else { return false }
        } else if known == nil {
            // All of it lies before what was told: it was told whole and has changed, or it comes too late.
            if let reached, facts.firstSeen < reached, let end = facts.end, end.time <= reached {
                return false
            }
        }
        guard let run = runs[record.run]?.run, let stored = StoredConnection(record, of: run, names: names) else {
            return refuse(id)
        }
        if let known, known.hasBegun, stored.takesBack(known.stored) {
            return false
        }
        followed[id, default: Followed(stored: stored)].stored = stored
        return true
    }

    /// Whether a connection was open in the day, or is.
    func isOfDay(_ facts: FlowFacts) -> Bool {
        facts.end.map { max($0.time, facts.firstSeen) >= book.start } ?? true
    }

    /// Counts a connection that no page can say, and says whether nothing was told of it.
    mutating func refuse(_ id: ConnectionID) -> Bool {
        refused.insert(id)
        return followed.removeValue(forKey: id)?.hasBegun != true
    }
}

// MARK: - What is told

private extension DayTeller {
    /// Up to which moment everything is known.
    struct Reach {
        /// Up to where the day was read, or `nil` when no run says.
        let through: Date?
        /// The moment the connections were read up to by their first sightings, while there are more: in seconds since
        /// 1970, as the store has it, since a date made from that may be another in its last bit.
        let before: Double?
        /// Whether changes that were not read may lie before any moment.
        let isHeld: Bool

        init(_ part: Connections?, through: Date?) {
            self.through = through
            guard let part, part.hasMore else {
                (before, isHeld) = (nil, false)
                return
            }
            switch part.to {
            case let .firstSeen(seconds, _, _): (before, isHeld) = (seconds, false)
            case .changed: (before, isHeld) = (nil, true)
            }
        }

        /// Whether everything that the day was read for is in reach.
        var isWhole: Bool {
            before == nil && !isHeld
        }

        /// Whether everything up to and at a moment is known.
        func holds(_ moment: Date) -> Bool {
            !isHeld && through.map { moment <= $0 } ?? true
                && before.map { moment.timeIntervalSince1970 < $0 } ?? true
        }
    }

    /// Each stretch in which a source only looked, when it is new or has changed. It has no place in time among the
    /// inputs, so it waits for nothing.
    mutating func stretchInputs(_ frame: FlowDayFrame) -> [BurstGrouper.Input] {
        var inputs: [BurstGrouper.Input] = []
        for record in frame.runs where record.run.hasLooks {
            guard let stretch = LookedOnly(
                from: book.clock.shown(record.run.started),
                to: record.progress.ended.map(book.clock.shown),
                interval: frame.longestIntervals[record.id]
            ), stretches[record.id] != stretch else { continue }
            stretches[record.id] = stretch
            inputs.append(.lookedOnly(stretch))
        }
        return inputs
    }

    /// Each gap when it is new, and one in the processes when it has changed.
    mutating func gapInputs(_ now: DayGaps, within reach: Reach) -> [BurstGrouper.Input] {
        var inputs: [BurstGrouper.Input] = []
        for (key, gap) in now.all where gaps[key] != gap && reach.holds(gap.from) {
            gaps[key] = gap
            let shown = StreamGap(
                stream: gap.stream,
                from: book.clock.shown(gap.from),
                to: book.clock.shown(gap.to),
                reason: gap.reason
            )
            inputs += [shown].compactMap(\.self).map { .gap($0) }
        }
        return inputs
    }

    /// What there is to tell of the connections, or `nil` when what was told of one no longer holds.
    mutating func connectionInputs(
        in frame: FlowDayFrame,
        _ gaps: DayGaps,
        within reach: Reach
    ) -> [BurstGrouper.Input]? {
        var inputs: [BurstGrouper.Input] = []
        for (id, known) in followed {
            guard reach.holds(known.stored.facts.firstSeen), let run = runs[known.stored.runID] else { continue }
            var known = known
            let given = known.tell(
                StoredConnection.Reading(
                    run: run,
                    longestInterval: frame.longestIntervals[run.id],
                    gaps: gaps,
                    through: reach.through ?? .distantPast,
                    clock: book.clock
                ),
                within: reach
            )
            switch given {
            case let .some(given):
                inputs += given.map { .connection($0) }
                followed[id] = known.isDone ? nil : known
                done[id] = known.isDone ? known.stored.facts.firstSeen : nil
            case nil:
                guard refuse(id) else { return nil }
            }
        }
        return inputs
    }
}

private extension DayTeller.Followed {
    /// What there is to tell of it: its first sighting when that was not told, and it as it stands when that is new.
    /// One that ended after what is in reach is open there, and is told so where looks saw it. It is `nil` when there
    /// are no words for it, or when it ended before it was last told to be open.
    mutating func tell(
        _ reading: StoredConnection.Reading,
        within reach: DayTeller.Reach
    ) -> [ConnectionActivity]? {
        let moment = stored.moment(reading)
        if stored.isOver, let told, moment < told.moment {
            return nil
        }
        let isWhole = reach.holds(moment)
        let latest = isWhole ? moment : stored.lastLook(reading).flatMap { reach.holds($0) ? $0 : nil }
        let isNew = latest.map { latest in
            told.map { $0.moment < latest || $0.moment == latest && $0.revision != stored.revision } ?? true
        } ?? false
        let first = stored.facts.firstSeen
        var given: [ConnectionActivity?] = []
        // As it stands is its first sighting too when nothing came after that.
        if !hasBegun, !isNew || latest != first || isWhole && stored.isOver {
            given.append(stored.open(at: first, reading))
        }
        if let latest, isNew {
            given.append(isWhole ? stored.latest(reading) : stored.open(at: latest, reading))
            told = (stored.revision, latest)
            isDone = isWhole && stored.isOver
        }
        hasBegun = true
        let all = given.compactMap(\.self)
        return all.count == given.count ? all : nil
    }
}

private extension FlowDayPosition {
    /// The change it goes on from once every connection was read by its first sighting.
    var revision: Int64 {
        switch self {
        case let .firstSeen(_, _, revision), let .changed(revision): revision
        }
    }
}

private extension FlowDayFrame {
    /// How far the day's connections were read, or `nil` when no run says: what the source that is furthest behind has
    /// been read through, or once every run is over, the latest any of them was.
    var connectionsReadThrough: Date? {
        let goingOn = runs.filter { $0.progress.ended == nil }.map(\.progress.readThrough)
        return goingOn.min() ?? runs.map { max($0.progress.readThrough, $0.progress.ended ?? .distantPast) }.max()
    }
}
