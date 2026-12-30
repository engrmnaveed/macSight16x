// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the Agents list says of its state (F3), each with a heading and the lines under it, and where it stands.
///
/// The frame's Unavailable state gives the wrong reason for sessions, which come from the process stream and the
/// registry and need nothing from network visibility (the lead's ruling Q7 on M2-12): its heading and caption are kept
/// only for finding possible agents, which needs the names of model providers, and its detail says so (the lead's
/// re-ruling of Q7, F3 on the review). A notice stands in place of the rows only when the page has nothing to list.
/// The page maker gives `shown(_:listsRows:)` the notices that apply and whether it lists an agent's, a bot's or a
/// possible agent's row, and shows what it returns, where it says (ruling K2 on the check). The offline banner is the
/// one every view shares, and the loading state has no words.
///
/// **Why an agent that runs may have no row** is told by what is known of the sessions going on (`all(of:formatter:)`),
/// in one place for the list, Glance and the Now page. "No agents found." is one of these and is reached there alone.
public enum AgentsNotice: Sendable, Hashable {
    /// No agent or bot runs (F3, Empty): only on a page with nothing to list, and only where that is known
    /// (`SessionsGoingOn.isNone`).
    case empty
    /// Sight reads no sessions: before the app is given a source of them (Q7), or where the service that looks for
    /// them could not start. Only on a page with nothing to list.
    case notVisibleYet
    /// The list of agents and bots could not be read, so Sight recognizes none (Q7; decision #49 f and g).
    case registryRefused
    /// Sight saw what runs and has stopped seeing it.
    case cannotTell
    /// Sight has not looked yet, or has not asked yet who signed every program that ran before it.
    case stillLooking
    /// So many go on that have no row yet (`SessionsGoingOn.notStored`).
    case notListedYet(Count)
    /// The same where one of them may never have a row on the page, since not all that is stored of the day was read
    /// (`SessionsGoingOn.areAllRowsRead`). It promises none.
    case notListed(Count)
    /// So many go on in other people's logins on this Mac, which are not listed (`../decisions.md` #62 a).
    case inAnotherAccount(Count)
    /// Possible agents cannot be found while network visibility is off (F3, Unavailable; Q7 re-ruled): a line under
    /// the list when agents are listed, and under "No agents found." when none is (ruling P1 on the list's view).
    case possibleAgentsNeedNetworkVisibility

    /// How many agents a notice speaks of, one or more.
    public struct Count: Sendable, Hashable {
        let number: Int
        /// The number as a person reads it.
        let said: String

        /// Makes it, or gives `nil` for none.
        public init?(_ number: Int, formatter: SightFormatter) {
            guard number > 0 else { return nil }
            self.number = number
            said = formatter.count(number)
        }

        fileprivate func text(one: AgentsNotListedKey, other: AgentsNotListedKey) -> String {
            Plural.key(for: number, one: one, other: other).text(said)
        }
    }

    /// Where a notice stands on the page.
    public enum Placement: Sendable, Hashable, CaseIterable {
        /// In place of the rows: the page has nothing to list.
        case inPlaceOfRows
        /// A line under the rows the page lists, or under what stands in their place.
        case underTheRows
    }

    /// A notice the page shows, and where.
    public struct Shown: Sendable, Hashable {
        /// The notice.
        public let notice: AgentsNotice
        /// Where it stands.
        public let placement: Placement

        /// Pairs a notice with where it stands.
        public init(notice: AgentsNotice, placement: Placement) {
            self.notice = notice
            self.placement = placement
        }
    }
}

// MARK: - Which are shown, and where

public extension AgentsNotice {
    /// What a list of these sessions has to say of the agents and bots that run and are not in it: that there is none
    /// at all, each reason why there may be one, or nothing where every one is listed.
    static func all(of goingOn: SessionsGoingOn, formatter: SightFormatter) -> Set<AgentsNotice> {
        switch goingOn.sessions {
        case .unknown(.notCovered):
            return [.notVisibleYet]
        case .unknown(.notReported):
            return [goingOn.hasStopped ? .cannotTell : .stillLooking]
        case .known:
            guard !goingOn.isNone else { return [.empty] }
            let notStored = Count(goingOn.notStored, formatter: formatter)
            return Set([
                goingOn.firstPassEnded ? nil : .stillLooking,
                notStored.map { count in
                    goingOn.areAllRowsRead ? .notListedYet(count) : .notListed(count)
                },
                Count(goingOn.inOtherAccounts, formatter: formatter).map { .inAnotherAccount($0) },
            ].compactMap(\.self))
        }
    }

    /// The notices a page shows, and where, of `notices`, those that apply (the lead's rulings K2 on the check and P1
    /// on the list's view). With rows listed, each that may stand under them does. With nothing to list, only the one
    /// that claims least stands in place of the rows, in this order:
    ///
    /// 1. "Agents aren't visible yet." (Sight reads nothing yet), alone: the network notice beside it would imply that
    ///    recognized agents would then appear.
    /// 2. The refused registry's notice (Sight recognizes none), alone.
    /// 3. That Sight can't tell, that it is still looking, that some run and are not listed, that some run in another
    ///    account: the first of these, alone. The next is said once the one before it is no longer so.
    /// 4. "No agents found.", with the network notice under it while network visibility is off: agents can be found and
    ///    none was, and only possible agents cannot (P1).
    ///
    /// `listsRows` says whether the page lists any agent's, bot's or possible agent's row. The Apps and macOS rows do
    /// not count, so a page with apps online and no agent says "No agents found." in place of the agents' rows, as F3's
    /// Empty frame draws it.
    static func shown(_ notices: Set<AgentsNotice>, listsRows: Bool) -> [Shown] {
        let ordered = notices.sorted { $0.place < $1.place }
        let said: [AgentsNotice] = if listsRows {
            ordered
        } else if let first = ordered.first, first != .empty {
            [first]
        } else {
            ordered
        }
        return said.compactMap { notice in
            notice.placement(listsRows: listsRows).map { Shown(notice: notice, placement: $0) }
        }
    }

    /// Where the notice stands on a page that lists an agent's, a bot's or a possible agent's row (`listsRows`; the
    /// Apps and macOS rows do not count) or lists none, or `nil` where it is not said: "No agents found." and "Agents
    /// aren't visible yet." only on a page with nothing to list, the network notice always under what the page says of
    /// its agents, and every other in place of the rows there and under them otherwise. When several apply,
    /// `shown(_:listsRows:)` says which are shown.
    func placement(listsRows: Bool) -> Placement? {
        switch self {
        case .empty, .notVisibleYet: listsRows ? nil : .inPlaceOfRows
        case .registryRefused, .cannotTell, .stillLooking, .notListedYet, .notListed, .inAnotherAccount:
            listsRows ? .underTheRows : .inPlaceOfRows
        case .possibleAgentsNeedNetworkVisibility: .underTheRows
        }
    }

    /// The place among the notices: the one that claims least is first.
    private var place: Int {
        switch self {
        case .notVisibleYet: 0
        case .registryRefused: 1
        case .cannotTell: 2
        case .stillLooking: 3
        case .notListedYet: 4
        case .notListed: 5
        case .inAnotherAccount: 6
        case .empty: 7
        case .possibleAgentsNeedNetworkVisibility: 8
        }
    }
}

// MARK: - The words

public extension AgentsNotice {
    /// The notice's first line.
    var heading: Sentence {
        let text = switch self {
        case .empty: AgentsNoticeKey.noAgentsFound.text()
        case .notVisibleYet: AgentsNoticeKey.notVisibleYet.text()
        case .registryRefused: AgentsNoticeKey.registryRefused.text()
        case .cannotTell: AgentsNotListedKey.cannotTell.text()
        case .stillLooking: AgentsNotListedKey.stillLooking.text()
        case let .notListedYet(count): count.text(one: .notListedYet, other: .severalNotListedYet)
        case let .notListed(count): count.text(one: .notListed, other: .severalNotListed)
        case .inAnotherAccount: AgentsNotListedKey.noneInYourAccount.text()
        case .possibleAgentsNeedNetworkVisibility: AgentsNoticeKey.networkVisibilityOff.text()
        }
        return Sentence(body: text)
    }

    /// The first line on a page that has the card of the apps with an agent inside right under it: of `empty` "No
    /// agents found outside the apps below.", since "No agents found." would seem to deny the card (the owner's
    /// decision of 30 December 2026, M2-41). Every other notice reads there as anywhere.
    var headingOverMarkedApps: Sentence {
        self == .empty ? Sentence(body: AgentsNoticeKey.noneOutsideTheApps.text()) : heading
    }

    /// The line under the heading, or `nil`.
    var detail: Sentence? {
        let text: String? = switch self {
        case .empty: AgentsNoticeKey.whenYouRunOne.text()
        case .cannotTell: AgentsNotListedKey.stoppedSeeing.text()
        case .stillLooking: AgentsNotListedKey.checkingWhatRuns.text()
        case let .notListedYet(count): count.text(one: .usuallyShows, other: .usuallyShow)
        case .inAnotherAccount: alone.body
        case .possibleAgentsNeedNetworkVisibility: AgentsNoticeKey.findsPossibleAgents.text()
        case .notVisibleYet, .registryRefused, .notListed: nil
        }
        return text.map { Sentence(body: $0) }
    }

    /// A quiet line under the notice, or `nil`.
    var caption: Sentence? {
        switch self {
        case .possibleAgentsNeedNetworkVisibility: Sentence(body: AgentsNoticeKey.vitalsWithoutIt.text())
        default: nil
        }
    }

    /// What it says where one line has to say it, with no row above it, as in Glance.
    var alone: Sentence {
        guard case let .inAnotherAccount(count) = self else { return heading }
        return Sentence(body: StatusKey.twoSentences.text(
            count.text(one: .inAnotherAccount, other: .severalInOtherAccounts), AgentsNotListedKey.onlyYours.text()
        ))
    }
}

extension AgentsNotice {
    /// What it says under rows, and under what stands in their place, each a whole sentence.
    var underRows: [Sentence] {
        switch self {
        case .stillLooking:
            [Sentence(body: AgentsNotListedKey.mayBeMore.text())]
        case let .notListedYet(count):
            [Sentence(body: count.text(one: .moreNotListedYet, other: .severalMoreNotListedYet))]
        case let .inAnotherAccount(count):
            [Sentence(body: count.text(one: .moreInAnotherAccount, other: .severalMoreInOtherAccounts))]
        case .cannotTell, .notListed:
            [heading]
        case .empty, .notVisibleYet, .registryRefused, .possibleAgentsNeedNetworkVisibility:
            [heading, detail].compactMap(\.self)
        }
    }
}

public extension Sentence {
    /// What the page says when a read of what it lists did not answer in time: "Sight couldn't read what's running." It
    /// is no `AgentsNotice`, since no reading says it, and it stands alone.
    static var agentsNotRead: Sentence {
        Sentence(body: AgentsNoticeKey.notRead.text())
    }

    /// The line under `agentsNotRead`: "It tries again every minute."
    static var agentsReadAgain: Sentence {
        Sentence(body: AgentsNoticeKey.triesAgain.text())
    }

    /// The line under a short Agents list that says the list is complete (F3, Very little): "Bots and other agents
    /// appear here when they run." Not for a list whose registry names no bot: there `noBotsRecognized` is said.
    static var agentsListComplete: Sentence {
        Sentence(body: AgentsNoticeKey.othersAppearWhenTheyRun.text())
    }

    /// The line in place of an empty Bots group when the list of agents names no bot (a proposal, the lead's ruling Q23
    /// on M2-12): "Sight's list of agents has no bots yet, so it recognizes none."
    static var noBotsRecognized: Sentence {
        Sentence(body: AgentsNoticeKey.noBotsRecognized.text())
    }
}
