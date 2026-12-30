// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// An app's name in the Apps row once it is open (B6; the lead's ruling Q20 on M2-12): its program's through the
    /// name rules, with its span, as Activity names an actor. Another account's program is named the same way. What
    /// only looks like part of macOS is one entry, "Software that looks like part of macOS", since nothing says how
    /// many programs it is.
    static func appName(_ actor: ActorToday, context: SentenceContext) -> Sentence {
        Sentence(body: actor.subject.actorPhrase(atStart: true, tool: nil, context: context))
    }

    /// What an app did today, beside its name: "2 services · sent 1.5 MB", each figure said as
    /// `serviceTotals(_:context:)` says it ("At least 2 services" where Sight saw only part, "2 services and 1 address"
    /// where one has no name), with no count of new services, as the Apps row has none.
    ///
    /// - A browser, or another app with a place that is not kept: "8 connections · sent 2.0 MB", never a count of
    ///   services (the owner's ruling of 16 December 2026).
    /// - Another account's program: "Another account on this Mac · 1 connection · sent 12 KB". Its connections alone
    ///   are said, and nothing is judged of it (`../decisions.md` #62 a).
    /// - With no figure to say: "Online today", or "Another account on this Mac" alone.
    static func appDetail(_ actor: ActorToday, context: SentenceContext) -> Sentence {
        let formatter = context.formatter
        let sent = sentPart(actor.totals, formatter)
        guard actor.subject.account == .person else {
            let connections = connectionsPart(actor.connections, leading: false, formatter)
            let said = totalsPart(places: connections, sent: sent, leading: false)
                .map { AgentsListKey.anotherAccountAnd.text($0) }
            return Sentence(body: said ?? RowKey.anotherAccount.text())
        }
        let places = placesPart(actor.totals, withNew: false, leading: true, formatter)
        return totalsPart(places: places, sent: sent, leading: true).map { Sentence(body: $0) } ?? onlineToday
    }

    /// "Online today": the line of something that connected today with no figure to say.
    static var onlineToday: Sentence {
        Sentence(body: AgentsListKey.onlineToday.text())
    }

    /// The line over the apps when Sight knows one of them to be a browser (`ActorToday.isBrowser`): "Sight doesn't
    /// keep what the apps on your list of browsers are connected to."
    static var browsersNotKept: Sentence {
        Sentence(body: AgentsListKey.listedBrowsersNotKept.text())
    }

    /// What a row sent today, for the long form of the list, which has room for no more (F3, Very much): "sent 3.4 MB",
    /// or "sent at least 640 KB". Of a session that began before today it is "sent 640 KB today", since the row also
    /// says how long the session has run. `nil` when there is no figure to say.
    static func sentToday(_ totals: ServiceTotals, context: SentenceContext) -> Sentence? {
        sentPart(totals, context.formatter).map { sent in
            Sentence(body: totals.isTodaysPart ? AgentsListKey.sentToday.text(sent) : SummaryKey.sent.text(sent))
        }
    }

    /// The line under a list too long to draw whole: "3 more rows aren't shown.", and then what a person would want to
    /// know of them: "Some are possible agents.", "Some are reachable from your network." or, when that is not known of
    /// any that listens, "Some may be reachable from your network." `nil` for no row.
    static func rowsNotShown(
        runs: [AgentRun],
        possibleAgents: [PossibleAgentEvidence],
        context: SentenceContext
    ) -> Sentence? {
        let count = runs.count + possibleAgents.count
        guard count > 0 else { return nil }
        var parts = [
            Plural.key(for: count, one: AgentsListKey.rowNotShown, other: .rowsNotShown)
                .text(context.formatter.count(count)),
        ]
        if !possibleAgents.isEmpty {
            let key = Plural.key(for: count, one: AgentsListKey.isPossibleAgent, other: .someArePossibleAgents)
            parts.append(key.text())
        }
        if runs.contains(where: { $0.exposure == .known(.anyDeviceOnYourNetwork) }) {
            parts.append(Plural.key(for: count, one: AgentsListKey.isReachable, other: .someAreReachable).text())
        } else if runs.contains(where: { $0.exposure == .known(.notKnown) }) {
            parts.append(Plural.key(for: count, one: AgentsListKey.mayBeReachable, other: .someMayBeReachable).text())
        }
        return joined(parts)
    }

    /// The title of the possible agents' group in the long form of the list: "Possible agents".
    static var possibleAgentsTitle: Sentence {
        Sentence(body: AgentsListKey.possibleAgents.text())
    }

    /// The status line of a list with possible agents and no agent or bot: "1 program may be an agent." `nil` for none.
    /// It calls no program an agent.
    static func possibleAgentsStatus(_ count: Int, context: SentenceContext) -> Sentence? {
        guard count > 0 else { return nil }
        let key = Plural.key(for: count, one: AgentsListKey.programMayBeAnAgent, other: .programsMayBeAgents)
        return Sentence(body: key.text(context.formatter.count(count)))
    }

    /// What stands under the rows, or under "No agents found.", as one line: first what the day lacks of its
    /// connections (`lacks`, `Sentence.connectionsLacking(_:context:)`), since that is of what the page shows; then
    /// several notices in the order given (`AgentsNotice.shown(_:listsRows:)`), which are of what it does not. `nil`
    /// for none.
    ///
    /// The long form of the list (F3, Very much) has no closing line, so there `noBotsRecognized` ends this one when
    /// the list of agents names no bot (`recognizesBots`; the lead's ruling Q23 on M2-12).
    static func agentsNotices(
        _ notices: [AgentsNotice],
        lacks: Sentence?,
        recognizesBots: Bool = true
    ) -> Sentence? {
        let said = [lacks?.body].compactMap(\.self) + notices.flatMap { $0.underRows.map(\.body) }
        return joined(recognizesBots ? said : said + [noBotsRecognized.body])
    }

    /// The one line that Glance and the Now page have under their agents, or in their place where none is listed: what
    /// the day lacks of its connections (`lacks`), and why an agent that runs may not be there (`notices`), which comes
    /// first where nothing is above it. `nil` for neither. That no agent runs is not said there, nor what the possible
    /// agents need, which are the list's.
    static func activeRunsNotice(
        _ notices: Set<AgentsNotice>,
        lacks: Sentence?,
        listsRows: Bool
    ) -> Sentence? {
        let shown = AgentsNotice.shown(notices, listsRows: listsRows).map(\.notice)
            .filter { $0 != .empty && $0 != .possibleAgentsNeedNetworkVisibility }
        let lacks = [lacks?.body].compactMap(\.self)
        return joined(
            listsRows ? lacks + shown.flatMap { $0.underRows.map(\.body) } : shown.map(\.alone.body) + lacks
        )
    }

    /// Whole sentences one after another. They hold no names: the notices and counts have none.
    private static func joined(_ sentences: [String]) -> Sentence? {
        guard let first = sentences.first else { return nil }
        return Sentence(body: sentences.dropFirst().reduce(first) { StatusKey.twoSentences.text($0, $1) })
    }
}
