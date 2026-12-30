// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// How densely commands ran through a session: how many began in each stretch of its time, and how many in all, for the
/// Commands lane of its page (B7; docs/engineering/views.md §14.11).
///
/// The time is the one the session's ledger covers, so a session that began before the day has the commands of today
/// alone, as its other figures are. **All in all is the least there were** where one may have been missed: the source
/// only looks from time to time, a gap in the process stream lies in the time, the stream was not read up to now, or
/// Sight first saw the session already running. A stretch that such a gap or such an unread time lies in is not known.
/// One in which the looks went on (`StreamGap.looksWentOn`) is no such gap: they counted all through it, and a lane
/// left blank there would be blank when an agent is busiest.
public struct SessionCommands: Sendable, Equatable {
    /// How many slices of the lane beside it a stretch has: enough that its commands can be drawn apart.
    static let slicesInStretch = 5

    /// A stretch of the time and how many commands began in it.
    public struct Stretch: Sendable, Hashable {
        /// When it begins.
        public let start: Date
        /// When it ends. The last one may end after the time drawn does.
        public let end: Date
        /// How many commands began in it, or why that is not known.
        public let count: Observed<Int>
    }

    /// How many ran in all.
    public let total: Figure<Int>

    /// The stretches, one after another from the start of the time drawn to its end.
    public let stretches: [Stretch]

    /// Counts the commands that began at these moments, as a source with this coverage told of them, in the time a
    /// session's ledger covers. The inputs are those the ledger was made from: they say what was missed of the process
    /// stream, and how far it was read.
    public init(began: [Date], coverage: Coverage, inputs: [BurstGrouper.Input], of day: LedgerDay) {
        let cut = SessionSlices(of: day)
        let time = day.coverage.time
        var isShort = Array(repeating: false, count: cut.count)
        var read = LedgerReading(of: .processes)
        for input in inputs {
            if case let .gap(gap) = input, gap.stream == .processes, gap.mayHaveMissed, !gap.looksWentOn {
                for slice in cut.slices(from: gap.from, to: gap.to) {
                    isShort[slice] = true
                }
            } else if case let .watermark(watermark) = input {
                read.note(watermark)
            }
        }
        if time.isBehind(readThrough: read.value, at: day.coverage.moment) {
            let from = if case let .known(through) = read.value {
                through
            } else {
                cut.start
            }
            for slice in cut.slices(from: from, to: cut.end) {
                isShort[slice] = true
            }
        }
        var counts = Array(repeating: 0, count: cut.count)
        for moment in began where moment >= cut.start && moment <= cut.end {
            // A start belongs to what comes after it, so one as a slice begins is that slice's.
            let place = Int((moment.timeIntervalSince(cut.start) / cut.length).rounded(.down))
            counts[min(place, cut.count - 1)] += 1
        }
        let isWhole = time.startWasSeen && !isShort.contains(true)
        total = Figure(
            counting: counts.reduce(0, +),
            weakest: isWhole ? coverage : coverage.weaker(.sampled)
        )
        stretches = stride(from: 0, to: cut.count, by: Self.slicesInStretch).map { first in
            let last = min(first + Self.slicesInStretch, cut.count) - 1
            let count: Observed<Int> = if coverage == .unavailable {
                .unknown(.notCovered)
            } else if isShort[first ... last].contains(true) {
                .unknown(.notReported)
            } else {
                .known(counts[first ... last].reduce(0, +))
            }
            return Stretch(start: cut.bounds(of: first).start, end: cut.bounds(of: last).end, count: count)
        }
    }
}
