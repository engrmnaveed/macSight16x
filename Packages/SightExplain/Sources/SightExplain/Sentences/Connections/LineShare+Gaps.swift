// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

extension LineShare {
    /// When each gap that ends a line at 1× began, the earliest first (views.md §12.4).
    ///
    /// A line that went on over a gap would say of a time nobody looked that its program was connected in it. But every
    /// such line is of looks, and says no more than that they found the program connected: between two of them nobody
    /// looks either, and the page says so once. A look that comes a little late only makes that time a little longer.
    /// So a line goes on over it while it is no longer than the wait Sight gives itself between looks for a signature
    /// and for a session's start, three looks (`FlowPipeline.signatureWait`), and ends where it is longer.
    ///
    /// What is measured is the time nobody looked, not the gap. A gap starts at a look and ends at one, so where every
    /// look comes late, one short gap after another, each is a time of its own. Two that overlap are one time, and so
    /// are the one in which Sight was not running and the one from its start to its first look, since that one starts
    /// at no look.
    static func partings(by gaps: [StreamGap]) -> [Date] {
        var partings: [Date] = []
        var unseen: (starts: [Date], end: Date)?
        for gap in gaps.sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
            if let time = unseen, gap.from < time.end || gap.from == time.end && gap.reason == .known(.notLooking) {
                unseen = (time.starts + [gap.from], max(time.end, gap.to))
            } else {
                partings += parting(unseen)
                unseen = ([gap.from], gap.to)
            }
        }
        return partings + parting(unseen)
    }

    /// Where the gaps of one time in which nobody looked started, or nothing for a time that ends no line. Each start
    /// parts, so that what a look found where one of the gaps touches the next is not told as seen after both.
    private static func parting(_ unseen: (starts: [Date], end: Date)?) -> [Date] {
        guard let unseen, let start = unseen.starts.first,
              unseen.end.timeIntervalSince(start) > FlowPipeline.signatureWait / .seconds(1)
        else { return [] }
        return unseen.starts
    }
}
