// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the Now page takes of Activity's day (views.md §16.5): the day's own lines, worded once for both pages, and
/// those of what came since the person last looked.
///
/// **What is newer is asked of each connection, before any are joined.** A line can stand for connections from before
/// the look and after it: "Claude Code was connected to 13 addresses.", of which two are new. Under "Since you last
/// looked" the whole line would say eleven too many, at a time from before the look, and left out it would tell the
/// person nothing of the two. So the connections first seen after the look are grouped by themselves, and joined and
/// worded by the day's own functions: "Claude Code was connected to 2 addresses.", at the first of the two.
///
/// What the day knows as a whole goes for them too: the verb its sources allow, which programs are browsers, and the
/// stretches in which Sight could not see.
extension ActivityWording {
    /// The newest lines of the day at a moment, under the heading that is true of them, with what else the Now page
    /// takes of that read. `lastLook` is when the person last looked, or `nil` where that is not known. `agents` is the
    /// agents' day that the page has beside the lines: a session that it treats as a browser's has no place here
    /// either, from then on on both pages, also while the source still has some.
    ///
    /// It leaves how Activity's own page is told as it is: which form its days have is chosen as that page shows.
    func forNow(through moment: Date, lastLook: Date?, agents: ActorsLedger) -> NowActivity {
        browsers.count(of: agents)
        let inputs = Inputs(source.inputs(moment))
        let day = group(inputs)
        let words = words(of: day, at: moment, depth: .glance)
        let events = events(
            through: moment, depth: .glance, starts: source.sessionStarts(moment), verb: words.verb
        ).lines
        let gaps = gapLines(day.gaps, through: moment, with: words)
        let worded = whole.word(day, with: words)
        let told = Self.newestFirst(worded.lines + events)
        let newer = newer(than: lastLook, of: inputs, in: day, with: words)
        let calendar = context.formatter.calendar
        let since = lastLook.flatMap { look in
            NowLines(
                Self.timeline(
                    newer.lines + events.filter { $0.line.time > look }, gaps.filter { $0.time > look }, at: moment
                ),
                lastLook: look,
                calendar: calendar
            )
        }
        return NowActivity(
            lines: since ?? NowLines(Self.timeline(told, gaps, at: moment), lastLook: nil, calendar: calendar),
            newestNotable: told.first { $0.line.notice != nil }?.line.time,
            looking: day.coverage.looking(source: nil, context: context),
            connectionsReadThrough: words.watermark.observedThrough(.connections),
            worded: worded.count + newer.count
        )
    }

    /// Lets go of what was grouped and worded for the lines since the last look. On a long day it is as large as the
    /// day's own, and it is of use only while the page is in sight: the look ends there, and the next one has others.
    /// Where it does not end, since no read was shown, they are made once more.
    func letGoOfNewer() {
        sinceLook = nil
    }

    /// The lines of the connections first seen after the look, each worded once. They are kept while the look is the
    /// same and the page is in sight.
    private func newer(than look: Date?, of inputs: Inputs, in day: Day, with words: Words) -> Worded {
        guard let look else {
            sinceLook = nil
            return Worded()
        }
        var newer = sinceLook.flatMap { $0.firstSeenAfter == look ? $0 : nil }
            ?? Connections(firstSeenAfter: look, context: context)
        // Held once, so that what is kept of it is changed in place.
        sinceLook = nil
        newer.apply(inputs)
        let worded = newer.word(
            Day(bursts: browsers.withoutPlaces(newer.bursts), gaps: day.gaps, coverage: day.coverage), with: words
        )
        // The page can go while its read is made. Nothing would let go of these then.
        sinceLook = Task.isCancelled ? nil : newer
        return worded
    }

    /// Lines and gaps as a timeline at 1×, which is what the page picks from.
    private static func timeline(_ lines: [ToldLine], _ gaps: [ActivityGapLine], at moment: Date) -> ActivityTimeline {
        ActivityTimeline(lines: newestFirst(lines).map(\.line), now: moment, depth: .glance, gaps: gaps)
    }
}
