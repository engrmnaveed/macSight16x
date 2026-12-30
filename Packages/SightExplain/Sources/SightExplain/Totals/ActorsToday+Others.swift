// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Everything the Agents list has under its agents and bots (B6): the person's apps, macOS, and other accounts'
/// programs.
public extension ActorsToday {
    /// The person's apps and programs that connected today, with the mark or without it: neither agents nor bots, nor
    /// possible agents, which have rows of their own, nor what Sight read as macOS's, nor another account's. One Sight
    /// knows nothing about is among them, and so is, as one entry, all that only looks like part of macOS
    /// (`looksLikeMacOS`). The one that sent the most comes first, by the least it may be where that is all Sight
    /// knows; one whose amount is not known at all comes after, and those that tie keep the order they first appeared
    /// in, with the entry for what looks like macOS last.
    var apps: [ActorToday] {
        let own = actors.filter { actor in
            guard actor.subject.account == .person else { return false }
            return switch actor.subject.kind {
            case .app, .program, .notKnown: true
            case .agent, .bot, .possibleAgent, .system: false
            }
        }
        return Self.mostSentFirst(own + [looksLikeMacOS].compactMap(\.self))
    }

    /// The programs of other accounts on this Mac that connected today, in the order of `apps`. They are told as
    /// another account's and by their connections alone, and nothing of them is judged or offered for classification
    /// (`../decisions.md` #62 a).
    var otherAccounts: [ActorToday] {
        Self.mostSentFirst(actors.filter { $0.subject.account == .another })
    }

    /// Why one of the day's actors has the mark "Agent inside", or `nil` for one that has none.
    func mark(of actor: ActorToday) -> AgentsInside.Mark? {
        agentsInside.mark(of: actor.subject)
    }

    /// The apps with an agent inside, in the order of `apps`: a group of their own in the Agents list, always in sight,
    /// and so not in the Apps row.
    var markedApps: [ActorToday] {
        apps.filter { mark(of: $0) != nil }
    }

    /// Every program the Apps row opens to, in its order: the person's apps but for those of `markedApps`, then other
    /// accounts' programs. The row's title and its line are of these and no others (`appsSummary`), so that they agree
    /// with the rows under them.
    var appsRow: [ActorToday] {
        apps.filter { mark(of: $0) == nil } + otherAccounts
    }

    /// The Apps row's figures, over `appsRow`, or `nil` when it lists nothing. A place two programs reached is one, and
    /// places that are not kept, a browser's for the most part, are not counted (the owner's ruling of 16 December
    /// 2026).
    var appsSummary: AppsSummary? {
        let programs = appsRow
        guard !programs.isEmpty else { return nil }
        return AppsSummary(
            programs,
            missed: mayHaveMissed,
            isReadThrough: watermark?.connections.isKnown == true && !isBehind
        )
    }

    /// What the connections Sight read as macOS's own add up to over the day, or `nil` when there were none: the rest
    /// only looks like macOS's, and is one of `apps`. Where one of its places is not kept, a browser's own helper's for
    /// one, it is told by its connections, as an app is (`ServiceTotals.connections`).
    var macOS: ServiceTotals? {
        readAsMacOS?.totals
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

extension ActorToday {
    /// Whether it is what only looks like part of macOS, and was not read as macOS's own.
    var onlyLooksLikeMacOS: Bool {
        subject.kind == .system && subject.basis.strength != .observed
    }

    /// Whether it may stand for several programs, so that a count with it in is the least there are: one Sight knows
    /// nothing about, and what only looks like part of macOS, since a source can give all of macOS one identifier.
    var mayBeSeveral: Bool {
        subject.kind == .notKnown || onlyLooksLikeMacOS
    }
}

private extension AppsSummary {
    /// The figures of the programs that connected, which agree as they are made: those online now are among them. An
    /// actor that may stand for several apps (`ActorToday.mayBeSeveral`) makes the count of apps a lower bound; so does
    /// a time in which an app may have connected unseen (`missed`), which makes the totals ones too. How many are
    /// online now is of this moment and not over the day, by the timeline's own reading, which does not call a
    /// connection open that was last heard of before a gap (a limit, views.md §14.5). With the connection stream not
    /// read, or read less far than now (`ActorsToday.isBehind`), it is not known.
    ///
    /// That a browser's places are not among the places counted is a line of its own on the page
    /// (`Sentence.browsersNotKept`), for the person's own browsers. Nothing on it says so of any other program's that
    /// are not kept, so with one the places are the least there were.
    init(_ actors: [ActorToday], missed: Bool, isReadThrough: Bool) {
        let sum = ConnectionSum(actors)
        let seen = sum.missingSome(missed)
        let missing: UnknownReason? = actors.contains(where: \.mayBeSeveral) ? .notReported : nil
        apps = Figure(counting: actors.count, missing: missing, weakest: seen.existence)
        onlineNow = isReadThrough
            ? Figure(counting: actors.count(where: \.isOnlineNow), missing: missing, weakest: sum.existence)
            : Figure(notKnown: .notReported)
        let leavesOut = actors.contains { $0.sum.notKept > ($0.isBrowser ? $0.sum.ofBrowser : 0) }
        totals = ServiceTotals(ofKept: seen, leavesOut: leavesOut)
    }
}

private extension ConnectionSum {
    /// What several actors' connections add up to. It has names where one of the sums does, and each has them where the
    /// day's sources do.
    init(_ actors: [ActorToday]) {
        self.init(hasNames: false)
        for actor in actors {
            add(actor.sum)
        }
    }
}
