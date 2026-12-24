// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The agents and bots that Glance lists under "Active now" (A3) and the Now view under "Working now" (B1): which of
/// them show, in which order, and the line that stands for the rest (F1, Very much).
///
/// It takes the rows of the Agents list as they are (`ListedRun.listed`), so the three places have one reading of the
/// day, and within a group one order.
///
/// - **The order.** The agents working, then those of whom neither can be told, then the bots, then those idle, as A3
///   has it: a bot is always on, so it stands before an agent that waits.
/// - **The Now view leaves out the agents that are idle**, since its card says "Working now". They are in neither its
///   rows nor its line.
/// - **Four rows at most**, and then "5 more agents and 3 bots".
public struct ActiveRuns: Sendable, Equatable {
    /// How many rows show at most (F1: "Four rows at most, then one line for the rest").
    public static let most = 4

    /// The rows that show, in their order.
    public let rows: [ActiveRunRow]

    /// "5 more agents and 3 bots", or `nil` when every one shows.
    public let more: Sentence?

    /// The rows of a place.
    ///
    /// `today` is the day the runs were listed from, which says who each is talking to, and `now` the moment their
    /// states were read at, as the Agents list has it. `isOffline` is whether this Mac has no network path.
    public init(
        _ listed: [ListedRun],
        today: ActorsToday,
        isOffline: Bool,
        now: Date,
        in place: StatusSentence.Place,
        context: SentenceContext
    ) {
        let groups: [AgentGroup] = switch place {
        case .glance: [.working, .running, .bots, .idle]
        case .window: [.working, .running, .bots]
        }
        let grouped = Dictionary(grouping: listed, by: \.group)
        let runs = groups.flatMap { grouped[$0] ?? [] }
        let shown = runs.prefix(Self.most)
        let names = Dictionary(grouping: shown) { Sentence.agentName($0.run, context: context) }
        rows = shown.map { listed in
            let isAlone = names[Sentence.agentName(listed.run, context: context)]?.count == 1
            let subject = listed.run.subject
            return ActiveRunRow(
                listed,
                ActiveRunRow.Moment(
                    talkingTo: today.talkingTo(subject),
                    isOffline: isOffline,
                    isBehind: today.isBehind,
                    now: now
                ),
                in: place,
                saysProject: !isAlone,
                context: context
            )
        }
        more = Self.more(runs.dropFirst(Self.most), context.formatter)
    }

    private static func more(_ hidden: some Collection<ListedRun>, _ formatter: SightFormatter) -> Sentence? {
        let bots = hidden.count { $0.group == .bots }
        let agents = hidden.count - bots
        let agentsPart = Plural.key(for: agents, one: ActiveRunKey.moreAgent, other: .moreAgents)
            .text(formatter.count(agents))
        switch (agents, bots) {
        case (0, 0):
            return nil
        case (_, 0):
            return Sentence(body: agentsPart)
        case (0, _):
            let key = Plural.key(for: bots, one: ActiveRunKey.moreBot, other: .moreBots)
            return Sentence(body: key.text(formatter.count(bots)))
        default:
            let key = Plural.key(for: bots, one: ActiveRunKey.bot, other: .bots)
            return Sentence(body: JoinPhrase.twoNames.text(agentsPart, key.text(formatter.count(bots))))
        }
    }
}

extension ActiveRuns: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<active runs>"
}
