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
/// person nothing of the two. So the connections first seen after the look are grouped by themselves
/// (`ActivitySinceLook`), and joined and worded by the day's own functions: "Claude Code was connected to 2
/// addresses.", at the first of the two.
///
/// What the day knows as a whole goes for them too: the verb its sources allow, which programs are browsers, and the
/// stretches in which Sight could not see.
extension ActivityWording {
    /// The newest lines of the day at a moment, under the heading that is true of them, with what else the Now page
    /// takes of that read, or why the day cannot be told. `lastLook` is when the person last looked, or `nil` where
    /// that is not known. `agents` is the agents' day that the page has beside the lines: a session that it treats as
    /// a browser's has no place here either, also while the source still has some, nor on Activity's page until the
    /// feed's day begins again. `source` tells the day to the lines since the look, and `day` is which of the feed's
    /// days it is asked for.
    ///
    /// It leaves how Activity's own page is told as it is: which form its days have is chosen as that page shows.
    func forNow(
        through moment: Date, lastLook: Date?, agents: ActorsLedger, since source: DaySource, of day: Int = 0,
        budget: LookBudget? = nil
    ) async -> NowActivity {
        do throws(DayNotTold) {
            guard begin(day), !Task.isCancelled else { throw DayNotTold(notice: .notRead) }
            for attempt in 0 ... 1 {
                let standing = try await stand(at: moment, context.formatter)
                if let lastLook, allowance?.look != lastLook || (budget != nil && allowance?.budget !== budget) {
                    await letGoOfNewer(for: allowance?.budget)
                    guard day == self.day, !Task.isCancelled else { throw DayNotTold(notice: .notRead) }
                    allowance = (lastLook, budget ?? LookBudget(lastLook))
                }
                let edition = validity
                do throws(DayNotTold) {
                    var activity = try await newest(standing, lastLook: lastLook, agents: agents, since: source)
                    activity.validity = validity
                    return activity
                } catch {
                    guard attempt == 0, let edition, !edition.isCurrent, day == self.day, !Task.isCancelled,
                          edition.day == self.source.browsers.edition.day,
                          self.standing != nil || whole.replay else { throw error }
                }
            }
            throw DayNotTold(notice: .notRead)
        } catch {
            return NowActivity(error.notice)
        }
    }

    /// Lets go of what was grouped and worded for the lines since the last look. On a long day it is as large as the
    /// day's own, and it is of use only while the page is in sight: the look ends there, and the next one has others.
    /// Where it does not end, since no read was shown, they are made once more.
    func letGoOfNewer(for budget: LookBudget? = nil) async {
        guard budget == nil || allowance?.budget === budget, let keeper = sinceLook else { return }
        sinceLook = nil
        if budget == nil, await keeper.answering {
            return
        }
        await keeper.revoke()
    }

    func discard(_ keeper: ActivitySinceLook) {
        if sinceLook === keeper {
            sinceLook = nil
        }
    }

    private func newest(
        _ standing: DayStanding, lastLook: Date?, agents: ActorsLedger, since source: DaySource
    ) async throws(DayNotTold) -> NowActivity {
        book?.count(of: agents)
        let moment = standing.moment
        var after: (Date, Worded)?
        let day = day
        if let lastLook, let budget = allowance?.budget {
            if !budget.exhausted {
                after = try await readNewer(standing, look: lastLook, source: source, budget: budget)
            }
            if budget.exhausted {
                // A limit reached by a superseded read cannot clear the next book or speak for it.
                try checkLook(budget, in: standing, day: day)
                await budget.discardBooks()
                try checkLook(budget, in: standing, day: day)
                hideBrowsers()
                return .tooMuch(at: moment)
            }
        } else if sinceLook != nil {
            await letGoOfNewer(for: allowance?.budget)
        }
        guard let book else { throw DayNotTold(notice: .notRead) }
        let words = book.words(at: moment, depth: .glance)
        let events = events(through: moment, depth: .glance, starts: standing.begun, verb: words.verb).lines
        let gaps = gapLines(book.gaps, through: moment, with: words)
        let worded = whole.word(book.browsers.withoutPlaces(whole.bursts), gaps: book.gaps, with: words)
        let told = Self.newestFirst(worded.lines + events)
        let calendar = context.formatter.calendar
        var (since, count): (NowLines?, Int) = (nil, worded.count)
        if let (look, newer) = after {
            count += newer.count
            since = NowLines(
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
            looking: book.coverage.looking(source: standing.existence, context: context),
            connectionsReadThrough: words.watermark.observedThrough(.connections),
            worded: count
        )
    }

    private func checkLook(_ budget: LookBudget, in standing: DayStanding, day: Int) throws(DayNotTold) {
        guard day == self.day, allowance?.budget === budget,
              self.standing?.position.book == standing.position.book, !Task.isCancelled
        else {
            throw DayNotTold(notice: .notRead)
        }
    }

    private func readNewer(
        _ standing: DayStanding, look: Date, source: DaySource, budget: LookBudget
    ) async throws(DayNotTold) -> (Date, Worded)? {
        guard let browsers = book?.browsers else { throw DayNotTold(notice: .notRead) }
        let day = day
        let keeper = sinceLook ?? ActivitySinceLook(
            look, source: source.sharing(self.source.browsers), context: context, budget: budget, owner: self
        )
        sinceLook = keeper
        let answer = await budget.read {
            await keeper.answer(at: standing.moment, without: browsers)
        }
        if budget.exhausted {
            return nil
        }
        guard let answer else { throw DayNotTold(notice: .notRead) }
        try checkLook(budget, in: standing, day: day)
        let result = try answer.get()
        guard browsers == book?.browsers else { throw DayNotTold(notice: .notRead) }
        hideBrowsers()
        guard result.edition.isCurrent else { throw DayNotTold(notice: .notRead) }
        book?.include(result.browsers)
        return (look, result.words)
    }

    /// Lines and gaps as a timeline at 1×, which is what the page picks from.
    private static func timeline(_ lines: [ToldLine], _ gaps: [ActivityGapLine], at moment: Date) -> ActivityTimeline {
        ActivityTimeline(lines: newestFirst(lines).map(\.line), now: moment, depth: .glance, gaps: gaps)
    }
}
