// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Everything the Agents list has under its agents and bots (B6): the person's apps, macOS, and other accounts'
/// programs.
public extension ActorsToday {
    /// The person's apps and programs that connected today, for the Apps row: neither agents nor bots, nor possible
    /// agents, which have rows of their own, nor macOS, nor another account's. One Sight knows nothing about is among
    /// them. The one that sent the most comes first, by the least it may be where that is all Sight knows; one whose
    /// amount is not known at all comes after, and those that tie keep the order they first appeared in.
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
    /// and places that are not kept, a browser's for the most part, are not counted (the owner's ruling of 16 December
    /// 2026).
    var appsSummary: AppsSummary? {
        let apps = apps
        guard !apps.isEmpty else { return nil }
        return AppsSummary(
            apps,
            missed: mayHaveMissed,
            isReadThrough: watermark?.connections.isKnown ?? false
        )
    }

    /// What macOS's own connections add up to over the day, or `nil` when it made none. Where one of its places is not
    /// kept, a browser's own helper's for one, it is told by its connections, as an app is
    /// (`ServiceTotals.connections`).
    var macOS: ServiceTotals? {
        let system = actors.filter { $0.subject.kind == .system && $0.subject.account == .person }
        guard !system.isEmpty else { return nil }
        return ServiceTotals(ConnectionSum(system).missingSome(mayHaveMissed))
    }

    private static func mostSentFirst(_ actors: [ActorToday]) -> [ActorToday] {
        actors.enumerated().sorted { first, second in
            switch (first.element.totals.sent.said?.number, second.element.totals.sent.said?.number) {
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
    /// actor Sight knows nothing about may stand for several apps, so with one the count of apps is a lower bound; so
    /// is it where an app may have connected unseen (`missed`), and so are the totals. How many are online now is of
    /// this moment and not over the day, by the timeline's own reading, which does not call a connection open that was
    /// last heard of before a gap (a limit, views.md §14.5). With the connection stream not read it is not known.
    init(_ actors: [ActorToday], missed: Bool, isReadThrough: Bool) {
        let sum = ConnectionSum(actors)
        let seen = sum.missingSome(missed)
        let missing: UnknownReason? = actors.contains { $0.subject.kind == .notKnown } ? .notReported : nil
        apps = Figure(counting: actors.count, missing: missing, weakest: seen.existence)
        onlineNow = isReadThrough
            ? Figure(counting: actors.count(where: \.isOnlineNow), missing: missing, weakest: sum.existence)
            : Figure(notKnown: .notReported)
        totals = ServiceTotals(ofKept: seen)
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
