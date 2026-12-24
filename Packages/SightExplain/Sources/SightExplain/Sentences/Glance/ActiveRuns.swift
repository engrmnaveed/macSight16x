// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The agents and bots that Glance lists under "Active now" (A3) and the Now view under "Working now" (B1): which of
/// them show, in which order, and the line that stands for the rest (F1, Very much).
///
/// It takes the rows of the Agents list as they are (`ListedDay`), so the three places have one reading of the day, and
/// within a group one order.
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

    /// The rows of a place on a day. `isOffline` is whether this Mac has no network path.
    public init(_ day: ListedDay, isOffline: Bool, in place: StatusSentence.Place, context: SentenceContext) {
        self.init(
            day.runs, today: day.today, isOfLooks: day.isOfLooks, isOffline: isOffline, now: day.now, in: place,
            context: context
        )
    }

    /// The rows of a place.
    ///
    /// `today` is the day the runs were listed from, which says who each is talking to, `isOfLooks` whether it is a day
    /// of looks (`ListedDay.isOfLooks`), and `now` the moment their states were read at, as the Agents list has it.
    init(
        _ listed: [ListedRun],
        today: ActorsToday,
        isOfLooks: Bool = false,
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
        rows = Self.numbered(Array(shown)) { listed, number in
            let isAlone = names[Sentence.agentName(listed.run, context: context)]?.count == 1
            return ActiveRunRow(
                listed,
                ActiveRunRow.Moment(
                    of: listed.run.subject, in: today, isOfLooks: isOfLooks, isOffline: isOffline, now: now
                ),
                in: place,
                tellApart: ActiveRunRow.TellApart(saysProject: !isAlone, number: number),
                context: context
            )
        }
        more = Self.more(runs.dropFirst(Self.most), context.formatter)
    }

    /// The rows made with no number, and again with one where their button would have the words of another's: two
    /// sessions of one agent in one project, or in none. The first to begin is the first, so that a number stays with
    /// its row whatever the order of the rows is.
    private static func numbered(
        _ shown: [ListedRun],
        row: (ListedRun, ActiveRunRow.Number?) -> ActiveRunRow
    ) -> [ActiveRunRow] {
        let rows = shown.map { row($0, nil) }
        let alike = Dictionary(grouping: rows, by: \.opens?.show)
        return rows.map { one in
            guard let words = one.opens?.show, let others = alike[words], others.count > 1 else { return one }
            let earlier = others.count { $0.listed.began(before: one.listed) }
            return row(one.listed, ActiveRunRow.Number(number: earlier + 1, count: others.count))
        }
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
