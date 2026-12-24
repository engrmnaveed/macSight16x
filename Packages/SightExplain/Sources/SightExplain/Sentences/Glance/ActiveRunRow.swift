// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One agent or bot in Glance or in the Now view, in words (A3, B1, F1).
///
/// **One rule for both places** (the lead's ruling R2 on M2-14). An agent with a connection open now is talking to
/// where it goes, in the timeline's own words for a place; with none open the row says its state, in the Agents list's
/// words. A bot is always on. The Now view has a bot's state and how long an agent has run beside the name, and says
/// neither twice: there a bot's line is who it is talking to, or none, and an agent's has its state without the length,
/// "Working." It says nothing of what an agent did inside a service, such as when it last checked its mail, since Sight
/// does not see that.
///
/// **An agent the list calls idle is idle here** (`AgentGroup`), whatever connection it keeps open: one that carries
/// nothing is no talk.
///
/// **Offline**, a row reads "Waiting for a connection" (F1). An idle agent waits for none, and one with a connection
/// open inside this Mac, such as to a model that runs on it, is still talking to it: only such a connection is said.
///
/// **While the connections are read less far than now** nobody is said to be talking to anyone
/// (`ActorsToday.talkingTo(_:)`), and a row says its state.
public struct ActiveRunRow: Sendable, Equatable {
    /// What VoiceOver hears of the button that opens the row and closes it.
    public struct Button: Sendable, Equatable {
        /// "Show what Claude Code is talking to".
        public let show: Sentence

        /// "Hide what Claude Code is talking to".
        public let hide: Sentence
    }

    /// The run, as the Agents list has it.
    public let listed: ListedRun

    /// "Claude Code".
    public let name: Sentence

    /// Beside the name: in Glance an agent's project ("acme-api"), and in the Now view with how long it has run
    /// ("acme-api · 50 min"), or a bot's state ("Always on · 19 days"). `nil` for a bot in Glance.
    public let about: Sentence?

    /// What it is doing now: "Talking to Anthropic", "Idle 22 min", "Always on · 19 days"; in the Now view as a whole
    /// sentence ("Talking to Anthropic."), or `nil` for a bot that is talking to no one.
    public let line: Sentence?

    /// What it reached, in the Now view: "14 services, 2 new", and "Today: 9 services" of a session older than today.
    /// `nil` with nothing to say, and in Glance, where the open row says it.
    public let places: Sentence?

    /// The words of the button that opens the row to what it reached, or `nil` for one that does not open: it reached
    /// nothing today, or it is in the Now view, which shows that beside it.
    public let opens: Button?

    /// What is known of the moment a row speaks of.
    struct Moment {
        /// Where its open connection goes, while that can be said. Offline it is one that stays on this Mac.
        let talkingTo: Destination?
        /// Whether it waits for the network: the Mac has no network path, and nothing says that a connection of it
        /// inside the Mac is open, or was when they were last read.
        let isWaiting: Bool
        /// Whether nothing can be said of whom it talks to now, only of whom it was talking to.
        let isPast: Bool
        let now: Date

        /// What a day knows of an actor at `now`. `isOffline` is whether this Mac has no network path.
        init(of subject: Subject, in today: ActorsToday, isOffline: Bool, now: Date) {
            talkingTo = isOffline ? today.talkingToThisMac(subject) : today.talkingTo(subject)
            isWaiting = isOffline && today.actor(subject)?.talkingToThisMac == nil
            isPast = today.isBehind || isWaiting
            self.now = now
        }
    }

    /// Which of several rows it is whose buttons would have the same words: the first to begin is 1.
    struct Number: Equatable {
        let number: Int
        let count: Int
    }

    /// What its button says besides the agent's name to tell it from another row's.
    struct TellApart {
        /// Whether it names its project too.
        let saysProject: Bool
        /// Its number, where the name and the project are another row's too.
        let number: Number?
    }

    /// The row of a run.
    init(
        _ listed: ListedRun,
        _ moment: Moment,
        in place: StatusSentence.Place,
        tellApart: TellApart,
        context: SentenceContext
    ) {
        let run = listed.run
        self.listed = listed
        name = .agentName(run, context: context)
        about = Self.about(run, in: place, now: moment.now, context: context)
        line = Self.line(run, moment, in: place, context: context)
        places = place == .window ? listed.totals.flatMap { Self.places($0, context.formatter) } : nil
        opens = place == .glance && listed.totals != nil
            ? Button(
                run,
                isPast: moment.isPast,
                project: tellApart.saysProject ? Self.projectPhrase(run, context) : nil,
                number: tellApart.number,
                context: context
            )
            : nil
    }

    private static func about(
        _ run: AgentRun,
        in place: StatusSentence.Place,
        now: Date,
        context: SentenceContext
    ) -> Sentence? {
        switch (place, run.subject.kind) {
        case (.glance, .bot): nil
        case (.glance, _): .agentProject(run, context: context)
        case (.window, .bot): .agentState(run, now: now, context: context)
        case (.window, _): .agentProjectAndLength(run, now: now, context: context)
        }
    }

    private static func line(
        _ run: AgentRun,
        _ moment: Moment,
        in place: StatusSentence.Place,
        context: SentenceContext
    ) -> Sentence? {
        let isBot = run.subject.kind == .bot
        let state = { Sentence.agentState(run, now: moment.now, saysActiveToday: false, context: context).body }
        let words: String? = if AgentGroup(run) == .idle {
            state()
        } else if moment.isWaiting {
            ActiveRunKey.waiting.text()
        } else if isBot, place == .glance {
            state()
        } else if let destination = moment.talkingTo {
            SentenceKey.talkingToRow.text(destination.sentencePhrase(context))
        } else if place == .window {
            // Its length is beside the project (`about`), and is said once.
            isBot ? nil : AgentGroup(run).word.text()
        } else {
            state()
        }
        return words.map { Sentence(body: place == .window ? AgentStatusKey.oneClause.text($0) : $0) }
    }

    /// What a run reached, in the Agents list's words for it, without what it sent.
    private static func places(_ totals: ServiceTotals, _ formatter: SightFormatter) -> Sentence? {
        let leads = !totals.isTodaysPart
        return Sentence.placesPart(totals, withNew: true, leading: leads, formatter)
            .map { Sentence(body: leads ? $0 : AgentsListKey.todaysPart.text($0)) }
    }

    /// A run's project inside a sentence, with the parent that tells it from another of its name, or `nil` when it has
    /// none with anything readable.
    private static func projectPhrase(_ run: AgentRun, _ context: SentenceContext) -> String? {
        guard case let .named(text, parent) = run.project else { return nil }
        let placed = { SentenceName(observed: $0, reserved: context.reserved).placed(.project, bracketed: false) }
        guard let name = placed(text) else { return nil }
        return switch parent {
        case .homeFolder: AgentRowKey.projectInHomeFolder.text(name)
        case let .named(folder): placed(folder).map { AgentRowKey.projectIn.text(name, $0) } ?? name
        case nil: name
        }
    }
}

private extension ActiveRunRow.Button {
    /// The words for a run, in the past while nothing can be said of now.
    init(
        _ run: AgentRun,
        isPast: Bool,
        project: String?,
        number: ActiveRunRow.Number?,
        context: SentenceContext
    ) {
        let agent = run.subject.agentPhrase(atStart: false, context: context)
        let keys: (show: ActiveRunKey, hide: ActiveRunKey) = switch (isPast, project) {
        case (false, nil): (.show, .hide)
        case (false, _?): (.showIn, .hideIn)
        case (true, nil): (.showPast, .hidePast)
        case (true, _?): (.showPastIn, .hidePastIn)
        }
        func words(_ key: ActiveRunKey) -> Sentence {
            let words = key.text(agent, project ?? "")
            guard let number else { return Sentence(body: words) }
            let count = context.formatter.count
            return Sentence(body: ActiveRunKey.numbered.text(words, count(number.number), count(number.count)))
        }
        show = words(keys.show)
        hide = words(keys.hide)
    }
}

extension ActiveRunRow: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<active run>"
}
