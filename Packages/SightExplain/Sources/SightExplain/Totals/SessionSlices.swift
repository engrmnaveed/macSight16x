// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The time a session's page draws, cut into slices of one length (docs/engineering/views.md §14.11).
///
/// They begin at the start of that time and stay where they are while it goes on: only the last one is still filling,
/// and it may end after the time does. When there would be more than `most`, they are cut longer, so the lane is as
/// coarse for a day as it is fine for an hour.
struct SessionSlices: Sendable, Equatable {
    /// The most slices a time is cut into: a bar and its gap stay wider than a point at the smallest window.
    static let most = 72

    /// The lengths a slice may have, in seconds. The last cuts a day and a half into `most`, and a longer time has a
    /// multiple of it.
    static let lengths: [TimeInterval] = [10, 30, 60, 120, 300, 600, 900, 1200, 1800]

    /// When the first begins.
    let start: Date

    /// When the time drawn ends.
    let end: Date

    /// How long each is, in seconds.
    let length: TimeInterval

    /// How many there are: one at least.
    let count: Int

    /// Cuts the time from `start` to `end`. An `end` before the start is taken as the start.
    init(from start: Date, to end: Date) {
        let last = max(start, end)
        let span = last.timeIntervalSince(start)
        let longest = Self.lengths.last ?? 1800
        let least = span / Double(Self.most)
        self.start = start
        self.end = last
        length = Self.lengths.first { $0 >= least } ?? longest * (least / longest).rounded(.up)
        count = max(1, Int((span / length).rounded(.up)))
    }

    /// When a slice begins and ends.
    func bounds(of slice: Int) -> (start: Date, end: Date) {
        (
            start.addingTimeInterval(Double(slice) * length),
            start.addingTimeInterval(Double(slice + 1) * length)
        )
    }

    /// The slice in which something counted at a moment is known to have moved: a count is of the time before it, so
    /// one taken as a slice ends belongs to that slice. A moment outside the time drawn is in the nearest slice.
    func slice(countedAt moment: Date) -> Int {
        let place = (moment.timeIntervalSince(start) / length).rounded(.up) - 1
        return Int(min(max(place, 0), Double(count - 1)))
    }

    /// The slices a time lies in, or a part of it does. A moment is in the slice that ends with it or holds it. A time
    /// that ends as the time drawn begins, or begins as it ends, is in none, and neither is one outside it.
    func slices(from: Date, to: Date) -> Range<Int> {
        guard from < to else {
            guard from == to, from >= start, from <= end else { return 0 ..< 0 }
            let place = slice(countedAt: from)
            return place ..< place + 1
        }
        // A time drawn with no length is one moment, which a time can hold and not only touch.
        guard to > start, from < end || start == end && from == end else { return 0 ..< 0 }
        let first = (max(from, start).timeIntervalSince(start) / length).rounded(.down)
        let last = (min(to, end).timeIntervalSince(start) / length).rounded(.up)
        let lower = Int(min(first, Double(count - 1)))
        return lower ..< max(lower + 1, Int(min(last, Double(count))))
    }

    /// The slices a time of the session's own connections lies in: as `slices(from:to:)`, and where it lies outside the
    /// time drawn the nearest one, which is where `slice(countedAt:)` puts what was counted there. The ledger counts
    /// it, so the lane may not leave it out unsaid.
    func nearestSlices(from: Date, to: Date) -> Range<Int> {
        guard from <= to else { return 0 ..< 0 }
        return slices(from: min(max(from, start), end), to: min(max(to, start), end))
    }
}
