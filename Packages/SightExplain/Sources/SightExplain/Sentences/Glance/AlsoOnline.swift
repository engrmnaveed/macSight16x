// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What else is online, under Glance's agents (A3, F1): the line "5 apps and macOS are also online.", and the short
/// list it opens to.
///
/// - **Who is counted.** The programs of the Agents list's Apps row (`ActorsToday.appsRow`) with a connection open
///   now, by the row's own rule for a figure (`AppsSummary.onlineNow`), so the two agree. A possible agent has a row of
///   its own there and none here, so here it is one of the apps, named by its program and never called an agent.
/// - **macOS** is named only where Sight read it as macOS from the process table as it stands. A program that only
///   looks like part of it is one of the apps, and says so in the list.
/// - **An agent or a bot is never counted:** it has a row, or is in the line for the rest of them (`ActiveRuns`).
public struct AlsoOnline: Sendable, Equatable {
    /// One program of the short list.
    public struct Program: Sendable, Equatable {
        /// What it is, which picks its mark.
        public let kind: Subject.Kind

        /// What it is called, as Activity names it.
        public let name: Sentence

        /// "Another account on this Mac", for a program of one; `nil` otherwise.
        public let detail: Sentence?
    }

    /// How many programs the short list names at most.
    public static let most = 40

    /// "5 apps and macOS are also online."
    public let line: Sentence

    /// The programs the line counts, in the Apps row's order, up to `most`. Empty when macOS alone is online, which the
    /// line has named.
    public let programs: [Program]

    /// "12 more.", under a list that is cut, or `nil`.
    public let more: Sentence?

    /// What else is online, or `nil` when nothing is or when that cannot be said: this Mac is offline, or the
    /// connections were read less far than now, so that one open then may have closed.
    ///
    /// `followsRows` is whether an agent or a bot is listed above the line, which is what "also" speaks of.
    public init?(_ today: ActorsToday, followsRows: Bool, isOffline: Bool, context: SentenceContext) {
        guard !isOffline, !today.isBehind, today.watermark?.connections.isKnown == true else { return nil }
        let system = today.actors.filter { $0.subject.kind == .system && $0.subject.account == .person }
        let isMacOSOnline = system.contains { $0.isOnlineNow && $0.subject.basis.strength == .observed }
        let counted = today.apps
            + today.actors.filter { $0.subject.kind == .possibleAgent && $0.subject.account == .person }
            + system.filter { $0.subject.basis.strength != .observed }
            + today.otherAccounts
        let online = counted.filter(\.isOnlineNow)
        let said = Self.count(online.count, of: counted).said
        guard let line = Self.line(said, isMacOSOnline: isMacOSOnline, followsRows: followsRows, context.formatter)
        else { return nil }
        self.line = Sentence(body: line)
        programs = online.prefix(Self.most).map { Program($0, context: context) }
        more = online.count > Self.most
            ? Sentence(body: SessionKey.more.text(context.formatter.count(online.count - Self.most)))
            : nil
    }

    /// How many of the day's programs are online, as the Apps row counts them (`AppsSummary.onlineNow`): one Sight
    /// knows nothing about may stand for several, and a program told of at looks may not be the only one.
    private static func count(_ online: Int, of programs: [ActorToday]) -> Figure<Int> {
        Figure(
            counting: online,
            missing: programs.contains { $0.subject.kind == .notKnown } ? .notReported : nil,
            weakest: programs.reduce(.exact) { $0.weaker($1.sum.existence) }
        )
    }

    private static func line(
        _ apps: (number: Int, isWhole: Bool)?,
        isMacOSOnline: Bool,
        followsRows: Bool,
        _ formatter: SightFormatter
    ) -> String? {
        guard let apps, apps.number > 0 else {
            return isMacOSOnline ? (followsRows ? AlsoOnlineKey.macOSToo : .macOS).text() : nil
        }
        let (one, other): (AlsoOnlineKey, AlsoOnlineKey) = switch (isMacOSOnline, followsRows) {
        case (true, true): (.appAndMacOSToo, .appsAndMacOSToo)
        case (true, false): (.appAndMacOS, .appsAndMacOS)
        case (false, true): (.appToo, .appsToo)
        case (false, false): (.app, .apps)
        }
        let count = Sentence.part(formatter.count(apps.number), isWhole: apps.isWhole, leading: true)
        return Plural.key(for: apps.number, one: one, other: other).text(count)
    }
}

private extension AlsoOnline.Program {
    init(_ actor: ActorToday, context: SentenceContext) {
        kind = actor.subject.kind
        name = .appName(actor, context: context)
        detail = actor.subject.account == .another ? Sentence(body: RowKey.anotherAccount.text()) : nil
    }
}

extension AlsoOnline: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<also online>"
}

extension AlsoOnline.Program: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<program online>"
}
