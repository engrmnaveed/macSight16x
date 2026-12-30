// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension Sentence {
    /// A run's name, at the start of its row (B6): the session's agent as a sentence names it
    /// (`Subject.agentPhrase`), with its span. A registry entry's name as it is; an observed name through the name
    /// rules, quoted as a reading quotes it, "A program named …" when it reads as another's, and "A program with no
    /// readable name" when nothing readable is left.
    static func agentName(_ run: AgentRun, context: SentenceContext) -> Sentence {
        Sentence(body: run.subject.agentPhrase(atStart: true, context: context))
    }

    /// A run's state line (B6, F3), at `now` on the run's clock.
    ///
    /// - An agent something was seen of in the last five minutes: "Working for 50 min" (B6).
    /// - An idle agent: "Idle 22 min · active 1 h 35 min today" (B6), or "Idle 14 min" (F3) when how long it was
    ///   active today is not known.
    /// - An agent of whom neither can be told: "Running for 50 min" (a proposal, the lead's ruling Q23 on M2-12).
    /// - A bot: "Always on · 19 days" (B6), whatever is known of it.
    ///
    /// A length Sight saw only part of reads "at least": a run Sight saw only after it began ("Working for at least 50
    /// min"), and a quiet that began before what Sight saw of it, which is any quiet not counted from the run's last
    /// activity ("Idle at least 22 min"). With no length to say (under a second, a time ahead of `now`, or one the
    /// formatter cannot show) the state stands alone: "Working", "Idle", "Running", "Always on" (proposals). Lengths
    /// come only from the formatter, never as "0 seconds".
    static func agentState(_ run: AgentRun, now: Date, context: SentenceContext) -> Sentence {
        agentState(run, now: now, saysActiveToday: true, context: context)
    }

    /// How long a run has run, beside its name in the Now view (B1): "50 min", "at least 50 min" for a run Sight saw
    /// only after it began (a proposal), and a bot's state, "Always on · 19 days"; `nil` for an agent with no length to
    /// say, by the rules of `agentState(_:now:context:)`.
    internal static func agentLength(_ run: AgentRun, now: Date, context: SentenceContext) -> Sentence? {
        guard run.subject.kind != .bot else { return agentState(run, now: now, context: context) }
        return ran(run, to: now, context.formatter).map { length, isWhole in
            Sentence(body: part(length, isWhole: isWhole, leading: false))
        }
    }

    /// A run's state line, with an idle agent's time active today or, where there is no room for it, without
    /// ("Idle 22 min", A3).
    internal static func agentState(
        _ run: AgentRun,
        now: Date,
        saysActiveToday: Bool,
        context: SentenceContext
    ) -> Sentence {
        let formatter = context.formatter
        let known = Self.ran(run, to: now, formatter)
        let ran = known?.length
        let atLeast = known?.isWhole == false
        guard run.subject.kind != .bot else {
            guard let ran else { return Sentence(body: AgentRowKey.alwaysOn.text()) }
            return Sentence(body: (atLeast ? AgentRowKey.alwaysOnForAtLeast : .alwaysOnFor).text(ran))
        }
        switch run.activity {
        case .working:
            guard let ran else { return Sentence(body: AgentStatusKey.working.text()) }
            return Sentence(body: (atLeast ? AgentRowKey.workingForAtLeast : .workingFor).text(ran))
        case .notCovered:
            guard let ran else { return Sentence(body: AgentStatusKey.running.text()) }
            return Sentence(body: (atLeast ? AgentRowKey.runningForAtLeast : .runningFor).text(ran))
        case let .idle(since, activeToday):
            let active = saysActiveToday ? activeToday : nil
            return idleState(run, since: since, activeToday: active, now: now, formatter)
        }
    }

    /// Where a run works (B6): "acme-api", with its span; "acme-api in work" or "acme-api in your home folder" when its
    /// name collides with another project's shown beside it (proposals, decision #60 d); "No project", "Project not
    /// known" (proposals), and the copy guide's "No readable name" for a name with nothing readable left. A project is
    /// a place, not an actor, so its name is shown even when it reads as another's. It stands alone in its cell, so the
    /// plain reading, which VoiceOver hears, always quotes it and its parent ("“acme-api”", the lead's ruling F5 on the
    /// review); the styled reading quotes a name that shows punctuation, as every reading does.
    static func agentProject(_ run: AgentRun, context: SentenceContext) -> Sentence {
        Sentence(body: projectAlone(run, context))
    }

    /// Where a run works and what it runs inside, on its row in the Agents list and on its page: "acme-api · Inside
    /// Terminal", with both names' spans, the project in the words of `agentProject(_:context:)`. An app that was
    /// recognized has its registry entry's name, "Inside Cursor". An observed name is a folder's, so it keeps the name
    /// rules of every observed name beside Sight's words: "Inside a program named Cursor" for one that reads as
    /// another's.
    ///
    /// Of a run that runs inside nothing, or whose host is not known or has no readable name, it is the project alone:
    /// nothing is said, and nothing guessed.
    static func agentPlace(_ run: AgentRun, context: SentenceContext) -> Sentence {
        let project = projectAlone(run, context)
        let name: SentenceName? = switch run.host {
        case let .recognized(entry): SentenceName(agent: entry)
        case let .app(text), let .program(text): SentenceName(observed: text, reserved: context.reserved)
        case .none, .notKnown: nil
        }
        guard let name, name.isReadable else { return Sentence(body: project) }
        let host = name.actorPhrase(atStart: false, slot: .tool)
        return Sentence(body: AgentRowKey.projectInside.text(project, host))
    }

    /// How far what a run listens on can be reached from, where that is worth a look (B6): "Reachable from your
    /// network" when any device on the network can reach it, "May be reachable from your network" (a proposal) when
    /// how far is not known for a listener; `nil` when only this Mac can, when it listens on nothing, and while
    /// listeners are not watched.
    static func agentReach(_ run: AgentRun) -> Sentence? {
        switch run.exposure {
        case .known(.anyDeviceOnYourNetwork): Sentence(body: AgentRowKey.reachable.text())
        case .known(.notKnown): Sentence(body: AgentRowKey.mayBeReachable.text())
        case .known(.thisMacOnly), .known(.none), .unknown: nil
        }
    }

    /// When a run was last active (F3): "Last active 03:10" earlier today, in the system's time format; "Last active 3
    /// min ago" or "Last active just now" within the hour; "Last active yesterday at 23:58" and "Last active on Dec 9
    /// at 23:58" before today (proposals, after `WhenPhrase`). `nil` when it is not known, while idleness is not
    /// covered (the lead's ruling F1 on the review: with processes alone the last activity is only the last process
    /// start or exit, so "Last active" would say how long the agent has been idle), or when the formatter cannot show
    /// the time. A moment ahead of `now` is read as `now`, as the status sentences and the idle rule read one, so no
    /// time to come is ever said (ruling F7).
    static func lastActive(_ run: AgentRun, now: Date, context: SentenceContext) -> Sentence? {
        guard run.activity != .notCovered, case let .known(last) = run.lastActive else { return nil }
        let moment = last > now ? now : last
        let formatter = context.formatter
        let stamp = formatter.timestamp(moment, now: now, context: .middleOfSentence)
        let clock = formatter.clockTime(moment)
        guard stamp != SightFormatter.placeholder, clock != SightFormatter.placeholder else { return nil }
        let when: String? = if stamp != clock {
            // Within the hour, or just now.
            stamp
        } else if formatter.calendar.isDate(moment, inSameDayAs: now) {
            // Earlier today, as F3 has it: the clock time with no "at".
            clock
        } else {
            WhenPhrase.moment(moment, now: now, formatter: formatter)
        }
        return when.map { Sentence(body: AgentRowKey.lastActive.text($0)) }
    }
}

private extension Sentence {
    /// The most a length may be to be said: a thousand years. Longer, a start can only be a clock that is wrong.
    static let longestLength: TimeInterval = 1000 * 365 * 24 * 60 * 60

    /// The words of `agentProject(_:context:)`, with their names marked.
    static func projectAlone(_ run: AgentRun, _ context: SentenceContext) -> String {
        switch run.project {
        case .none:
            return AgentRowKey.noProject.text()
        case .notKnown:
            return AgentRowKey.projectNotKnown.text()
        case let .named(text, parent):
            guard let name = SentenceName(observed: text, reserved: context.reserved).placedAlone(.project)
            else { return AgentRowKey.noReadableName.text() }
            switch parent {
            case nil:
                return name
            case .homeFolder:
                return AgentRowKey.projectInHomeFolder.text(name)
            case let .named(folder):
                // A parent with nothing readable left tells nothing apart, so it is left out, as `ProjectLabel` does.
                guard let placed = SentenceName(observed: folder, reserved: context.reserved).placedAlone(.project)
                else { return name }
                return AgentRowKey.projectIn.text(name, placed)
            }
        }
    }

    /// How long a run has run at `now`, as the formatter says it, and whether that is all of it, which it is not for
    /// one Sight saw only after it began; `nil` with no length to say.
    static func ran(
        _ run: AgentRun,
        to now: Date,
        _ formatter: SightFormatter
    ) -> (length: String, isWhole: Bool)? {
        switch run.start {
        case let .began(date): length(from: date, to: now, formatter).map { ($0, true) }
        case let .seenSince(date): length(from: date, to: now, formatter).map { ($0, false) }
        }
    }

    /// How long from `start` to `now`, as the formatter says it, or `nil` when there is no length to say: under a
    /// second, a start ahead of `now`, not a number, or longer than `longestLength`.
    static func length(from start: Date, to now: Date, _ formatter: SightFormatter) -> String? {
        let seconds = now.timeIntervalSince(start)
        guard seconds.isFinite, seconds >= 1, seconds < longestLength else { return nil }
        return formatter.duration(.seconds(seconds))
    }

    /// An idle agent's state line: "Idle 22 min · active 1 h 35 min today", "Idle 22 min", and "at least" when the
    /// quiet is not counted from its last activity (`IdleRule`), which is the only case in which it is how long the
    /// agent has been idle. The time active today follows `activeToday(_:since:now:start:_:)`, and is `nil` where the
    /// line has no room for it.
    static func idleState(
        _ run: AgentRun,
        since: Date,
        activeToday: Figure<Duration>?,
        now: Date,
        _ formatter: SightFormatter
    ) -> Sentence {
        guard let idle = length(from: since, to: now, formatter) else {
            return Sentence(body: AgentStatusKey.idle.text())
        }
        let exact = run.lastActive == .known(since)
        let said = activeToday.flatMap {
            Self.activeToday($0, since: since, now: now, start: run.start, formatter)
        }
        guard let (active, activeExact) = said else {
            return Sentence(body: (exact ? AgentRowKey.idleFor : .idleForAtLeast).text(idle))
        }
        let key: AgentRowKey = switch (exact, activeExact) {
        case (true, true): .idleActiveToday
        case (false, true): .idleAtLeastActiveToday
        case (true, false): .idleActiveAtLeastToday
        case (false, false): .idleAtLeastActiveAtLeastToday
        }
        return Sentence(body: key.text(idle, active))
    }

    /// How long an idle run was active today, as the formatter says it, and whether that is the whole of it (the
    /// lead's ruling F6 on the review), or `nil` when it is not said: the quiet began on another day than `now` (a run
    /// quiet since before today began was not active today, ruling K1), or the figure is not known, worked out from
    /// other facts, under a second, or longer than the day had gone on when the quiet began, all in the formatter's
    /// calendar. It is the whole of it only when the figure is exact and the run was seen from its start; a lower
    /// bound, or a run seen only after it began, reads "at least".
    static func activeToday(
        _ figure: Figure<Duration>,
        since: Date,
        now: Date,
        start: AgentRun.Start,
        _ formatter: SightFormatter
    ) -> (String, Bool)? {
        guard formatter.calendar.isDate(since, inSameDayAs: now),
              case let .known(duration) = figure.value, figure.coverage == .exact || figure.coverage == .sampled,
              let text = length(of: duration, formatter)
        else { return nil }
        let daySoFar = since.timeIntervalSince(formatter.calendar.startOfDay(for: since))
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        guard daySoFar.isFinite, seconds <= daySoFar else { return nil }
        guard case .began = start else { return (text, false) }
        return (text, figure.coverage == .exact)
    }

    /// A length as the formatter says it, or `nil` when it is under a second or longer than `longestLength`.
    static func length(of duration: Duration, _ formatter: SightFormatter) -> String? {
        guard duration >= .seconds(1), duration < .seconds(longestLength) else { return nil }
        return formatter.duration(duration)
    }
}
