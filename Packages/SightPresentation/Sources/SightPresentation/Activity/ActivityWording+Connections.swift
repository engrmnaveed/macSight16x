// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Connections grouped into bursts and worded, each burst once and again only when it can read otherwise
/// (`ActivityWording`, views.md §13.5 and §13.8).
extension ActivityWording {
    /// The connections of a day, or only those first seen after a moment: their bursts, and the lines and rows these
    /// were worded as. `ActivityWording` keeps the day's, and those that came since the person last looked at the Now
    /// page (`ActivityWording+Now.swift`). Each numbers its bursts for itself, so neither can take a line of the
    /// other's for its own.
    struct Connections {
        /// Only connections first seen after this are taken, or all of them with `nil`. It is asked of each
        /// connection, before any are joined, so no line of these has one that was there before.
        let firstSeenAfter: Date?
        private let context: SentenceContext

        private var grouper = BurstGrouper()
        /// The grouper gives each closed burst once. Keep its batches without another index by identifier.
        private var closed: [[Burst]] = []
        private var closedBytes = 0
        private var cache: [RunKey: WordedRun] = [:]
        private(set) var cachedBytes = 0

        /// The row each line that several connections share is, while the line is there, and how many rows were ever
        /// given, in any book: see `keepRows(of:)`.
        private var sharedRows: [SharedLine.Key: ActivityLine.Identity] = [:]
        private var sharedRowsGiven: UInt64 = 0

        init(firstSeenAfter: Date? = nil, context: SentenceContext) {
            self.firstSeenAfter = firstSeenAfter
            self.context = context
        }

        /// Every burst, in the order they opened.
        var bursts: [Burst] {
            (Array(closed.joined()) + grouper.bursts).sorted { $0.id < $1.id }
        }

        /// Applies what the day has gained since the last time.
        mutating func apply(_ inputs: [BurstGrouper.Input]) {
            let taken = inputs.filter { input in
                guard let firstSeenAfter, case let .connection(connection) = input else { return true }
                return connection.firstSeen > firstSeenAfter
            }
            let finished = grouper.apply(taken)
            if !finished.isEmpty {
                closed.append(finished)
                if firstSeenAfter != nil {
                    closedBytes += finished.capacity * MemoryLayout<Burst>.stride + 64
                    closedBytes += finished.reduce(0) { $0 + $1.nameBytes }
                }
            }
        }

        /// Lets go of the bursts and of all that was worded of them. The numbers go on, so none is given twice.
        mutating func letGo() {
            replay = false
            grouper = BurstGrouper(after: grouper)
            closed = []
            closedBytes = 0
            cache = [:]
            cachedBytes = 0
            sharedRows = [:]
        }

        /// Whether no burst and no word is kept. For tests.
        private(set) var replay = false

        /// Keep the already closed lines usable. Rebuild open groups and any groups that might
        /// join under their new key from masked inputs before taking another increment.
        mutating func hide(_ sessions: Set<SessionID>) {
            let mask = TimelineBrowsers(sessions: sessions)
            var seen: Set<SessionID> = []
            for burst in bursts {
                guard let id = burst.subject.session, sessions.contains(id), burst.destination != .ofBrowsersSession
                else { continue }
                if !burst.isClosed || !seen.insert(id).inserted {
                    replay = true
                }
            }
            if replay {
                closed = [mask.withoutPlaces(bursts)]
                grouper = BurstGrouper(after: grouper)
            } else {
                closed = closed.map(mask.withoutPlaces)
            }
            cache = [:]
            sharedRows = [:]
            cachedBytes = 0
        }

        var isEmpty: Bool {
            closed.isEmpty && grouper.bursts.isEmpty && cache.isEmpty && sharedRows.isEmpty
        }
    }

    /// A part of a run at a depth.
    struct RunKey: Hashable {
        let bursts: [BurstID]
        let depth: Depth
    }

    /// Bursts that are worded together, and the row of the page they are where they share one line at 1×.
    struct Part: Equatable {
        let bursts: [Burst]
        let row: ActivityLine.Identity?

        init(_ bursts: [Burst], row: ActivityLine.Identity? = nil) {
            self.bursts = bursts
            self.row = row
        }

        /// A shared line's key already holds its burst IDs. Closed bursts cannot change, and a
        /// browser mask changes the shared row's identity. Only the others still need comparing.
        var forComparison: Part {
            guard let row else { return self }
            return Part(bursts.filter { !$0.isClosed }, row: row)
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
            self.part == part.forComparison && self.sessions == sessions && self.words.verb == words.verb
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
}

extension ActivityWording.Connections {
    typealias Part = ActivityWording.Part
    typealias RunKey = ActivityWording.RunKey
    typealias SessionKey = ActivityWording.SessionKey
    typealias Words = ActivityWording.Words
    typealias Worded = ActivityWording.Worded
    typealias WordedRun = ActivityWording.WordedRun

    /// The connections of a read worded, each part once and again only when it can read otherwise. `gaps` are the times
    /// Sight could not see, and `sessions` the sessions' starts that the rows' detail strips read at 4×.
    mutating func word(
        _ all: [Burst], gaps: [StreamGap], with words: Words, sessions: [SessionKey: [SessionStart]] = [:],
        keep: ((Int) -> Bool)? = nil
    ) -> Worded {
        let depth = words.depth
        let shared = ConnectionTimeline.sharing(
            all, at: words.watermark, context: context, verb: words.verb, gaps: gaps
        )
        keepRows(of: shared.lines)
        // Past 1× each connection has a line of its own, so none of them is the row the line at 1× is.
        let runParts = shared.lines.map { Part($0.bursts, row: depth == .glance ? sharedRows[$0.key] : nil) }
            + ActivityWording.runs(of: shared.rest).flatMap(ActivityWording.parts).map { Part($0) }
        // The parts of every depth that are still parts, so a depth not shown keeps what it worded.
        let current = Set(runParts.map { $0.bursts.map(\.id) }).union(all.map { [$0.id] })
        var kept = cache.filter { current.contains($0.key.bursts) && $0.key.depth != depth }
        var worded = Worded()
        var bytes = 0
        for part in depth == .detail ? all.map({ Part([$0]) }) : runParts {
            let key = RunKey(bursts: part.bursts.map(\.id), depth: depth)
            let starts = depth == .detail
                ? part.bursts.map { ActivityWording.session(of: $0, in: sessions) } : []
            let made: WordedRun
            if let cached = cache[key], cached.isCurrent(for: part, sessions: starts, words: words) {
                made = cached
            } else {
                made = word(part, with: words, sessions: starts)
                worded.count += part.bursts.count
            }
            if let keep {
                bytes += key.bursts.capacity * MemoryLayout<BurstID>.stride
                bytes += made.part.bursts.capacity * MemoryLayout<Burst>.stride
                bytes += 1024 + made.lines.reduce(0) { $0 + 3072 + $1.line.spoken.utf8.count * 2 }
                guard keep(bytes) else { return Worded() }
            }
            kept[key] = made
            worded.lines += made.lines
            worded.rows += made.rows
        }
        cache = kept
        cachedBytes = bytes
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
            let made = lines.compactMap { ActivityWording.ToldLine($0, of: part) }
            return WordedRun(part: part.forComparison, words: words, sessions: sessions, lines: made, rows: [])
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

    /// Gives each shared line of a read its row: the one it had, or a new one, which no line had before. A line that is
    /// gone gives its row up.
    private mutating func keepRows(of lines: [SharedLine]) {
        var rows: [SharedLine.Key: ActivityLine.Identity] = [:]
        for line in lines {
            if let row = sharedRows[line.key] {
                rows[line.key] = row
            } else {
                rows[line.key] = ActivityLine.Identity(ActivityWording.firstSharedRow + sharedRowsGiven)
                sharedRowsGiven += 1
            }
        }
        sharedRows = rows
    }
}

extension ActivityWording.Connections {
    /// Closed bursts live in batches. Those still in the grouper need their working state and one
    /// index entry per open connection. The cache charges each worded group separately.
    var groupedBytes: Int {
        var bytes = closedBytes + closed.capacity * 8
        for burst in grouper.bursts {
            bytes += 4096 + burst.nameBytes + burst.openConnections * 1024
        }
        return bytes
    }
}

private extension Burst {
    var nameBytes: Int {
        var bytes = tools.named.capacity * MemoryLayout<ObservedString>.stride + hosts.named.capacity * 8
        if case let .observed(name) = subject.name {
            bytes += name.untrusted.utf8.count
        }
        for name in tools.named {
            bytes += name.untrusted.utf8.count
        }
        for host in hosts.named {
            bytes += host.untrustedBytes.capacity
        }
        return bytes
    }
}
