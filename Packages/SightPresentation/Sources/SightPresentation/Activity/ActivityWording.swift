// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// Groups the timeline's inputs and words its lines, off the main actor (views.md §12.3, §13.5).
///
/// **Grouping.** One grouper for the feed's life: each read applies only the changes not applied before
/// (`BurstGrouper.apply`), then the watermark, and keeps the bursts that closed; the bursts still open come from the
/// grouper each time.
///
/// **Wording, once per burst.** The bursts are split into runs that one line can never join across: a subject's bursts
/// (its actor and session) in the order of their first sightings, a run going on while a burst's first sighting is no
/// later than the latest activity of the run before it. `ConnectionTimeline` joins lines at 1× only within such a run,
/// so each run is worded alone and the lines are those of the whole day, in the same order (`ActivityFeedTests`). A
/// run's lines are kept with the run's bursts and the depth, and worded again only when a burst in it changed, or when
/// one is still open and the watermark moved, since a line about an open connection reads against the time. The cache
/// holds the runs of the latest read, at each depth worded.
actor ActivityWording {
    private let source: ActivitySource
    private let context: SentenceContext
    private var grouper = BurstGrouper()
    private var applied = 0
    private var closed: [BurstID: Burst] = [:]
    private var watermark: Watermark?
    private var cache: [RunKey: WordedRun] = [:]

    /// One read: the timeline, and how many bursts were worded for it.
    struct Read: Sendable {
        let timeline: ActivityTimeline
        let worded: Int
    }

    /// A run of bursts at a depth.
    struct RunKey: Hashable {
        let bursts: [BurstID]
        let depth: Depth
    }

    /// A run's lines as worded, with the bursts and the watermark they were worded from.
    struct WordedRun {
        let bursts: [Burst]
        let watermark: Watermark
        let lines: [ActivityLine]
    }

    init(source: ActivitySource, context: SentenceContext) {
        self.source = source
        self.context = context
    }

    /// The timeline at a moment, worded at a depth.
    func read(through moment: Date, depth: Depth) -> Read {
        let bursts = group(source.inputs(moment))
        let watermark = watermark ?? Watermark(
            connections: .unknown(.notReported),
            processes: .unknown(.notReported),
            now: moment
        )
        var lines: [ActivityLine] = []
        var worded = 0
        var kept: [RunKey: WordedRun] = [:]
        let runs = Self.runs(of: bursts)
        let current = Set(runs.map { $0.map(\.id) })
        for (key, run) in cache where current.contains(key.bursts) && key.depth != depth {
            kept[key] = run
        }
        for run in runs {
            let key = RunKey(bursts: run.map(\.id), depth: depth)
            if let cached = cache[key], cached.bursts == run,
               cached.watermark == watermark || run.allSatisfy(\.isClosed)
            {
                lines += cached.lines
                kept[key] = cached
                continue
            }
            let made = ConnectionTimeline.lines(of: run, at: watermark, depth: depth, context: context).compactMap {
                Self.line($0, of: run)
            }
            worded += run.count
            kept[key] = WordedRun(bursts: run, watermark: watermark, lines: made)
            lines += made
        }
        cache = kept
        // Newest first; at one time, the line whose first burst opened last first, as `ConnectionTimeline` orders.
        lines.sort { ($0.time, $0.id) > ($1.time, $1.id) }
        return Read(timeline: ActivityTimeline(lines: lines, now: moment, depth: depth), worded: worded)
    }

    /// Applies the changes not applied yet, then the watermarks, and gives every burst in the order they opened.
    private func group(_ inputs: [BurstGrouper.Input]) -> [Burst] {
        var changes: [BurstGrouper.Input] = []
        var watermarks: [BurstGrouper.Input] = []
        for input in inputs {
            if case let .watermark(mark) = input {
                watermarks.append(input)
                watermark = mark
            } else {
                changes.append(input)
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
        return (Array(closed.values) + grouper.bursts).sorted { $0.id < $1.id }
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

    /// A worded line as the view draws it: its first burst is its identity, and its subject's kind its mark. Every line
    /// `ConnectionTimeline` makes has a burst behind it.
    static func line(_ line: ConnectionLine, of run: [Burst]) -> ActivityLine? {
        guard let first = line.bursts.min() else { return nil }
        let kind = run.first { $0.id == first }?.subject.kind ?? .notKnown
        return ActivityLine(
            id: ActivityLine.Identity(first.serial),
            actor: ActivityLine.Actor(kind),
            sentence: line.sentence,
            time: line.time
        )
    }
}
