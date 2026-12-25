// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

extension LineShare {
    /// When each gap that ends a line at 1× began, the earliest first (views.md §12.4). Each gap of a time in which
    /// nobody looked parts, so that what a look found where one touches the next is not told as seen after both.
    static func partings(by gaps: [StreamGap]) -> [Date] {
        unseen(in: gaps).flatMap { $0.map(\.from) }
    }

    /// The times in which nobody looked for so long that they end a line, each by its gaps in the order they began.
    ///
    /// A line that went on over such a time would say of it that its program was connected. But every such line is of
    /// looks, and says no more than that they found the program connected: between two of them nobody looks either, and
    /// the page says so once. A look that comes a little late only makes that time a little longer. So a line goes on
    /// over it while it is no longer than the wait Sight gives itself between looks for a signature and for a session's
    /// start, three looks (`FlowPipeline.signatureWait`), and ends where it is longer.
    ///
    /// What is measured is the time nobody looked, not the gap. A gap starts at a look and ends at one, so where every
    /// look comes late, one short gap after another, each is a time of its own. Two that overlap are one time, and so
    /// are the one in which Sight was not running and the one from its start to its first look, since that one starts
    /// at no look.
    fileprivate static func unseen(in gaps: [StreamGap]) -> [[StreamGap]] {
        var times: [UnseenTime] = []
        for gap in gaps.sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
            if let end = times.last?.to, gap.from < end || gap.from == end && gap.reason == .known(.notLooking) {
                times[times.count - 1].gaps.append(gap)
                times[times.count - 1].to = max(end, gap.to)
            } else {
                times.append(UnseenTime(gaps: [gap], from: gap.from, to: gap.to))
            }
        }
        return times.filter { isLong(from: $0.from, to: $0.to) }.map(\.gaps)
    }

    /// One time in which nobody looked, by the gaps that make it.
    private struct UnseenTime {
        var gaps: [StreamGap]
        let from: Date
        var to: Date
    }

    /// Whether a time in which nobody looked ends a line.
    fileprivate static func isLong(from: Date, to: Date) -> Bool {
        to.timeIntervalSince(from) > FlowPipeline.signatureWait / .seconds(1)
    }
}

public extension ConnectionTimeline {
    /// The gaps that have a line of their own at 1×, in the order they began (views.md §13.8).
    ///
    /// On a day of looks those are the ones that end a line. A shorter one tells a person nothing: the page says once
    /// that short connections can be missed. Nor does a short one that is of one time with a long one, which tells that
    /// time. Where a time is long and none of its gaps is, they all have their line, since it ends others.
    ///
    /// Once a source of the day counts, the page may say no such thing, so every gap has its line.
    static func gapsToTell(_ gaps: [StreamGap], verb: ConnectionVerb) -> [StreamGap] {
        guard verb == .connected else { return gaps }
        return LineShare.unseen(in: gaps).flatMap { time in
            let long = time.filter { LineShare.isLong(from: $0.from, to: $0.to) }
            return long.isEmpty ? time : long
        }
    }
}
