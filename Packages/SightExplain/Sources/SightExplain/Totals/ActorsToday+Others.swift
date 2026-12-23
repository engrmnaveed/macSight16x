// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Everything the Agents list has under its agents and bots (B6): the person's apps, macOS, and other accounts'
/// programs.
public extension ActorsToday {
    /// The person's apps and programs that connected today, for the Apps row: neither agents nor bots, nor possible
    /// agents, which have rows of their own, nor macOS, nor another account's. One Sight knows nothing about is among
    /// them. The one that sent the most comes first; one whose amount is not known exactly comes after, and those that
    /// tie keep the order they first appeared in.
    var apps: [ActorToday] {
        Self.mostSentFirst(actors.filter { actor in
            guard actor.subject.account == .person else { return false }
            return switch actor.subject.kind {
            case .app, .program, .notKnown: true
            case .agent, .bot, .possibleAgent, .system: false
            }
        })
    }

    /// The programs of other accounts on this Mac that connected today, in the order of `apps`. They are told as
    /// another account's and by their connections alone, are never counted among the person's apps, and nothing of them
    /// is judged or offered for classification (`../decisions.md` #62 a).
    var otherAccounts: [ActorToday] {
        Self.mostSentFirst(actors.filter { $0.subject.account == .another })
    }

    /// The Apps row's figures, over `apps`, or `nil` when no app connected. A place two apps reached is one service,
    /// and a browser's places are not counted (the owner's ruling of 16 December 2026).
    var appsSummary: AppsSummary? {
        let apps = apps
        return apps.isEmpty ? nil : AppsSummary(apps, isReadThrough: watermark?.connections.isKnown ?? false)
    }

    /// What macOS's own connections add up to, or `nil` when it made none.
    var macOS: ServiceTotals? {
        let system = actors.filter { $0.subject.kind == .system && $0.subject.account == .person }
        return system.isEmpty ? nil : ServiceTotals(ConnectionSum(system))
    }

    private static func mostSentFirst(_ actors: [ActorToday]) -> [ActorToday] {
        actors.enumerated().sorted { first, second in
            switch (first.element.totals.sent.exact, second.element.totals.sent.exact) {
            case let (mine?, theirs?) where mine != theirs: mine > theirs
            case (_?, nil): true
            case (nil, _?): false
            default: first.offset < second.offset
            }
        }.map(\.element)
    }
}

private extension AppsSummary {
    /// The figures of the apps that connected, which agree as they are made: those online now are among the apps. An
    /// actor Sight knows nothing about may stand for several apps, so with one the count of apps is a lower bound. With
    /// the connection stream not read, how many are online now is not known.
    init(_ actors: [ActorToday], isReadThrough: Bool) {
        let sum = ConnectionSum(actors)
        let missing: UnknownReason? = actors.contains { $0.subject.kind == .notKnown } ? .notReported : nil
        apps = Figure(counting: actors.count, missing: missing, weakest: sum.existence)
        onlineNow = isReadThrough
            ? Figure(counting: actors.count(where: \.isOnlineNow), missing: missing, weakest: sum.existence)
            : Figure(notKnown: .notReported)
        totals = ServiceTotals(sum)
    }
}

private extension ConnectionSum {
    /// What several actors' connections add up to.
    init(_ actors: [ActorToday]) {
        self.init()
        for actor in actors {
            add(actor.sum)
        }
    }
}
