// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The status sentence at the top of Glance and of the Now view, and its second line (copy guide §4), chosen from the
/// facts of one moment (`StatusFacts`).
///
/// One call gives both places: Glance's short second line ("2 agents working." under "All quiet.", A3) and the window's
/// full sentence ("2 agents are working. Nothing new since 09:40.", B1) differ only by `Place`. The M1 words Glance
/// shows today stay in `GlanceStatusText`, which this uses for "Vitals are live." and "This Mac is offline.".
///
/// **Which state is said** (the lead's ruling L8), each rank with what the guide or the screen spec says of it:
/// 1. First run replaces everything: A5 shows vitals only, before network visibility is on (§4, First run).
/// 2. Protection off replaces everything: "Connections, agents and scopes are not being watched." (A6b; §5).
/// 3. Failure outranks the rest: "Until it's running again, Sight can't see connections or hold agents to their
///    scopes." (C6; §5, Protection failed).
/// 4. Held outranks review waiting and calm: A4 says "One thing needs you now." with "3 more to review" below it, and
///    B2 says it while 2 agents are working.
/// 5. Stopped shows for ten seconds, then becomes review waiting (A1), so it outranks review waiting.
/// 6. Busy outranks calm: busy is high load, "still nothing to decide"; calm is "nothing needs you" (A1).
///
/// Not cited, and ruling L8's alone: held above stopped, stopped above paused, paused above review waiting and busy,
/// and review waiting above busy. No frame shows two of these at once. Stopped above paused means that during a pause,
/// for ten seconds after Sight stops a connection (a paused agent's among them), the status reads "Stopped 1
/// connection from …" with the agents line under it, not "Agents are paused."; what it should say then comes with
/// M3's pause.
///
/// Busy names one actor using more than half of the CPU in use (`mostOfTheCPU`). A Mac under high load with no one
/// actor over half reads as if it were not busy, and so can read "All quiet." while A1's meter shows Busy: the
/// sentence names who, and no one is.
///
/// "All quiet." is said only when it is known (hard rule 12): when whether agents are paused, how many things wait in
/// review and the load are all known, no gap of either stream is current, and both streams were read through now.
/// Otherwise, with nothing above it to say, the status reads "Sight can't tell right now if all is quiet." (a
/// proposal), with the agents line, or the offline line, under it and never "Nothing new since …".
///
/// Offline replaces the agents line (F1: "This Mac is offline." under "All quiet."): wherever the second line would
/// hold the count of agents working, or nothing, while protection runs. It never takes the place of who is held or of
/// "Nothing new since".
///
/// What it never says: a count that is not known, or zero agents ("0 agents working"); "All quiet." on what is not
/// known; "Nothing new since …" unless both streams were read through now and no gap of either lies since (plan part
/// 5); a stop after its ten seconds.
public enum StatusSentence {
    /// Where the status is shown.
    public enum Place: Sendable, Hashable, CaseIterable {
        /// Glance: a short second line, in `caption` (A3, F1).
        case glance
        /// The main window's Now view: a full sentence in `body` (B1, B2, C6).
        case window
    }

    /// The status sentence and its second line.
    public struct Lines: Sendable, Hashable {
        /// The status sentence ("All quiet.").
        public let sentence: Sentence

        /// The second line, or `nil` for none.
        public let detail: Sentence?
    }

    /// How long a stop is the status before it becomes review waiting, in seconds (A1: "for 10 seconds").
    public static let stoppedShowsFor: TimeInterval = 10

    /// The share of the CPU in use above which one actor is "using most of the CPU" (plan part 3: more than half, over
    /// the last minute). **Verify** against M2-15's figures.
    public static let mostOfTheCPU = 0.5

    /// The status of a moment in a place, its names made now with `context`, its numbers and times through its
    /// formatter.
    public static func lines(_ facts: StatusFacts, in place: Place, context: SentenceContext) -> Lines {
        switch facts.protection {
        case .notTurnedOn:
            Lines(
                sentence: GlanceStatusText.sentence,
                detail: GlanceStatusText.detail(connectivity: facts.connectivity)
            )
        case .off:
            Lines(sentence: StatusKey.protectionOff.text(), detail: StatusKey.onlyShowingVitals.text())
        case let .failed(time):
            Lines(
                sentence: StatusKey.protectionFailed.text(),
                detail: place == .glance ? StatusKey.stillLive.text() : joined(
                    stopped(at: min(time, facts.watermark.now), now: facts.watermark.now, context.formatter),
                    StatusKey.stillLive.text()
                )
            )
        case let .sampled(agentsRunning):
            sampled(facts, agentsRunning: agentsRunning, in: place, context: context)
        case .running:
            protected(facts, in: place, context: context)
        }
    }

    /// The status on a day on which connections are only looked at now and then. It has a branch of its own, so that no
    /// fact leads from here to "All quiet." or to "Protection is off.": a look can miss a connection, and there is no
    /// protection that could be on (the lead's ruling on a sampled day's header, M2-14).
    ///
    /// "Vitals are live." is the sentence, with how many agents run under it, or the offline line. What waits, what was
    /// stopped, a pause and a review are not read, since with nothing that can hold or stop a connection there is none.
    ///
    /// The count has no "at least", although the day is a sample: it counts processes that are running and that the
    /// list shows, not connections, and a look at the processes sees every one that runs then.
    private static func sampled(
        _ facts: StatusFacts,
        agentsRunning: Observed<Int>,
        in place: Place,
        context: SentenceContext
    ) -> Lines {
        let detail = GlanceStatusText.detail(connectivity: facts.connectivity)
            ?? agentsRunningLine(agentsRunning, in: place, context.formatter)
        let sentence = busy(facts, context: context) ?? Sentence(body: GlanceStatusText.sentence)
        return Lines(sentence: sentence, detail: detail)
    }

    /// The status while protection runs, in ruling L8's order.
    private static func protected(_ facts: StatusFacts, in place: Place, context: SentenceContext) -> Lines {
        let formatter = context.formatter
        let offline = facts.connectivity == .notConnected ? GlanceStatusText.offline : nil
        let agents = offline ?? agentsLine(facts.agentsWorking, in: place, formatter)
        if let holds = facts.holds {
            let sentence = holds.count == 1 ? StatusKey.oneThingNeedsYou.text()
                : StatusKey.thingsNeedYou.text(formatter.count(holds.count))
            // A4 draws no second line under the held sentence in Glance.
            guard place == .window else { return Lines(sentence: sentence, detail: offline) }
            let held = holds.first.map { first in
                StatusKey.isHeld.text(first.actorPhrase(atStart: true, tool: nil, context: context))
            }
            return Lines(sentence: sentence, detail: joined(held, agents))
        }
        if let stop = facts.latestStop, shows(stop, now: facts.watermark.now),
           let sentence = Sentence.stoppedStatus(
               count: stop.count,
               actorPhrase: stop.actor.actorPhrase(atStart: false, tool: nil, context: context),
               formatter: formatter
           )
        {
            return Lines(sentence: sentence, detail: agents)
        }
        if case .known(true) = facts.agentsPaused {
            return Lines(sentence: StatusKey.agentsPaused.text(), detail: offline)
        }
        if case let .known(count) = facts.toReview, count > 0 {
            let key = Plural.key(for: count, one: StatusKey.thingToReview, other: .thingsToReview)
            return Lines(sentence: key.text(formatter.count(count)), detail: agents)
        }
        if let busy = busy(facts, context: context) {
            return Lines(sentence: busy, detail: agents)
        }
        guard knowsItIsQuiet(facts) else {
            return Lines(sentence: StatusKey.cannotTellIfQuiet.text(), detail: agents)
        }
        let quiet = place == .window ? nothingNew(facts, formatter) : nil
        return Lines(sentence: StatusKey.allQuiet.text(), detail: joined(agents, quiet))
    }

    /// "Busy: Claude Code is using most of the CPU.", or `nil` unless one actor is known to use more than half of the
    /// CPU in use (`mostOfTheCPU`). Nothing tells of it before M2-15.
    private static func busy(_ facts: StatusFacts, context: SentenceContext) -> Sentence? {
        guard case let .known(busy?) = facts.busy, busy.shareOfCPUInUse > mostOfTheCPU else { return nil }
        let actor = busy.actor.actorPhrase(atStart: false, tool: nil, context: context)
        return Sentence(lead: StatusKey.busyLead.text(), body: StatusKey.usingMostOfTheCPU.text(actor))
    }

    /// Whether "All quiet." is known: no fact it rests on is unknown, no stream's gap is current (one that ends at
    /// `now` or later: the stream has observed nothing after it yet), and both streams were read through `now`.
    ///
    /// The agents count is not among these facts: "All quiet." says nothing about it, and a count that is not known
    /// only leaves out the second line. A gap that ended before `now` leaves "All quiet." standing; it is
    /// "Nothing new since …" that it stops (`nothingNew`).
    private static func knowsItIsQuiet(_ facts: StatusFacts) -> Bool {
        let now = facts.watermark.now
        guard facts.agentsPaused.isKnown, facts.toReview.isKnown, facts.busy.isKnown,
              !facts.gaps.contains(where: { $0.to >= now }) else { return false }
        return StreamKind.allCases.allSatisfy { stream in
            guard case let .known(read) = facts.watermark.observedThrough(stream) else { return false }
            return read >= now
        }
    }

    /// "2 agents working." in Glance, "2 agents are working." in the window, or `nil` for a count that is not known
    /// or zero.
    private static func agentsLine(_ count: Observed<Int>, in place: Place, _ formatter: SightFormatter) -> String? {
        guard case let .known(count) = count, count > 0 else { return nil }
        let key = switch place {
        case .glance: Plural.key(for: count, one: StatusKey.agentWorking, other: .agentsWorking)
        case .window: Plural.key(for: count, one: StatusKey.agentIsWorking, other: .agentsAreWorking)
        }
        return key.text(formatter.count(count))
    }

    /// "2 agents running." in Glance, "2 agents are running." in the window as in the Agents list, or `nil` for a count
    /// that is not known or zero.
    private static func agentsRunningLine(
        _ count: Observed<Int>,
        in place: Place,
        _ formatter: SightFormatter
    ) -> String? {
        guard case let .known(count) = count, count > 0 else { return nil }
        let number = formatter.count(count)
        return switch place {
        case .glance: Plural.key(for: count, one: StatusKey.agentRunning, other: .agentsRunning).text(number)
        case .window: Plural.key(for: count, one: AgentStatusKey.agentIsRunning, other: .agentsAreRunning).text(number)
        }
    }

    /// Whether a stop is still the status: for `stoppedShowsFor` after it, and never before it.
    private static func shows(_ stop: StatusFacts.Stops, now: Date) -> Bool {
        let age = now.timeIntervalSince(stop.time)
        return age >= 0 && age < stoppedShowsFor
    }

    /// "Nothing new since 09:40.", or `nil` unless nothing could have been missed since the newest thing worth a look:
    /// both streams read through now, and no gap of either since (plan part 5). Another day reads as another day.
    private static func nothingNew(_ facts: StatusFacts, _ formatter: SightFormatter) -> String? {
        let now = facts.watermark.now
        guard let since = facts.newestNotable, since <= now else { return nil }
        for stream in StreamKind.allCases {
            guard case let .known(read) = facts.watermark.observedThrough(stream), read >= now else { return nil }
        }
        guard !facts.gaps.contains(where: { $0.to > since }) else { return nil }
        let clock = formatter.clockTime(since)
        guard clock != SightFormatter.placeholder else { return nil }
        guard !formatter.calendar.isDate(since, inSameDayAs: now) else { return StatusKey.nothingNewSince.text(clock) }
        let day = formatter.day(since, now: now, context: .middleOfSentence)
        guard day != SightFormatter.placeholder else { return nil }
        return StatusKey.nothingNewSince.text(WhenPhrase.dayAtTime.text(day, clock))
    }

    /// "It stopped at 10:01, 1 min ago." within the hour (C6); "It stopped at 08:01." or "It stopped yesterday at
    /// 23:58." after it; or `nil` when the formatter cannot show the time. The caller gives a time ahead of now as now
    /// ("It stopped at 10:02, just now."), so a clock that differs never words a time to come as past.
    private static func stopped(at time: Date, now: Date, _ formatter: SightFormatter) -> String? {
        let clock = formatter.clockTime(time)
        let stamp = formatter.timestamp(time, now: now, context: .middleOfSentence)
        guard clock != SightFormatter.placeholder, stamp != SightFormatter.placeholder else { return nil }
        guard stamp == clock else { return StatusKey.stoppedAtAgo.text(clock, stamp) }
        return WhenPhrase.moment(time, now: now, formatter: formatter).map { StatusKey.stoppedWhen.text($0) }
    }

    /// Two sentences of a second line, one after the other; either alone; or `nil` for neither.
    private static func joined(_ first: String?, _ second: String?) -> String? {
        switch (first, second) {
        case let (first?, second?): StatusKey.twoSentences.text(first, second)
        case let (only?, nil), let (nil, only?): only
        case (nil, nil): nil
        }
    }
}

private extension StatusSentence.Lines {
    /// Lines from what the templates put together.
    init(sentence: String, detail: String?) {
        self.init(sentence: Sentence(body: sentence), detail: detail)
    }

    init(sentence: Sentence, detail: String?) {
        self.init(sentence: sentence, detail: detail.map { Sentence(body: $0) })
    }
}
