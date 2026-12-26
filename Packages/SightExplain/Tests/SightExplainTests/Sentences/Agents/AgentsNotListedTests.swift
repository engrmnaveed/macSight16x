// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Why an agent that runs may have no row, by what is known of the sessions going on, and in which words the list,
/// Glance and the Now page say it (docs/engineering/views.md §14.1).
struct AgentsNotListedTests {
    static let context = AgentsWords.context

    /// What is known of the sessions. Unless it says otherwise: Sight has looked, and all of them were asked for.
    static func goingOn(
        _ sessions: Observed<[OngoingSession]> = .known([]),
        hasStopped: Bool = false,
        notStored: Int = 0,
        areAllRowsRead: Bool = true,
        inOtherAccounts: Int = 0,
        firstPassEnded: Bool = true
    ) -> SessionsGoingOn {
        SessionsGoingOn(
            sessions: sessions, hasStopped: hasStopped, notStored: notStored, areAllRowsRead: areAllRowsRead,
            inOtherAccounts: inOtherAccounts, firstPassEnded: firstPassEnded, observedThrough: .known(Clock.at(100))
        )
    }

    static func listed() throws -> Observed<[OngoingSession]> {
        try .known([ListedRunTests.session(ListedRunTests.Row(name: "listed")).0])
    }

    static func notices(_ goingOn: SessionsGoingOn) -> Set<AgentsNotice> {
        AgentsNotice.all(of: goingOn, formatter: context.formatter)
    }

    // MARK: - Which of them it is

    /// "No agents found." is a claim, so it is made only where every program was asked for and none is an agent, in no
    /// account of the Mac.
    @Test func `that no agents were found is said only where none runs`() throws {
        #expect(Self.notices(Self.goingOn()) == [.empty])
        let others = try [
            Self.goingOn(firstPassEnded: false), Self.goingOn(notStored: 1), Self.goingOn(inOtherAccounts: 1),
            Self.goingOn(notStored: 1, areAllRowsRead: false), Self.goingOn(Self.listed()),
            Self.goingOn(.unknown(.notCovered), firstPassEnded: false),
            Self.goingOn(.unknown(.notReported), firstPassEnded: false),
            Self.goingOn(.unknown(.notReported), hasStopped: true, firstPassEnded: false),
        ]
        for goingOn in others {
            #expect(!goingOn.isNone && !Self.notices(goingOn).contains(.empty))
        }
    }

    @Test func `each reason why one may not be listed is a notice of its own`() throws {
        let count = try AgentsNotice.count(2)
        for sessions in try [Observed.known([]), Self.listed()] {
            #expect(Self.notices(Self.goingOn(sessions, firstPassEnded: false)) == [.stillLooking])
            #expect(Self.notices(Self.goingOn(sessions, notStored: 2)) == [.notListedYet(count)])
            #expect(Self.notices(Self.goingOn(sessions, notStored: 2, areAllRowsRead: false)) == [.notListed(count)])
            #expect(Self.notices(Self.goingOn(sessions, inOtherAccounts: 2)) == [.inAnotherAccount(count)])
            #expect(Self.notices(Self.goingOn(sessions, notStored: 2, inOtherAccounts: 2, firstPassEnded: false))
                == [.stillLooking, .notListedYet(count), .inAnotherAccount(count)])
        }
        #expect(try Self.notices(Self.goingOn(Self.listed())).isEmpty, "every one is listed")
    }

    @Test func `where the sessions are not known, why is said`() {
        func notKnown(_ reason: UnknownReason, hasStopped: Bool = false) -> Set<AgentsNotice> {
            Self.notices(Self.goingOn(.unknown(reason), hasStopped: hasStopped, firstPassEnded: false))
        }
        #expect(notKnown(.notCovered) == [.notVisibleYet])
        #expect(notKnown(.notReported) == [.stillLooking])
        #expect(notKnown(.notReported, hasStopped: true) == [.cannotTell])
    }

    @Test func `there is no count of none`() {
        for number in [Int.min, -1, 0] {
            #expect(AgentsNotice.Count(number, formatter: Self.context.formatter) == nil)
        }
        #expect(AgentsNotice.Count(1200, formatter: Self.context.formatter)?.said == "1,200")
    }

    // MARK: - How long it may be so

    /// How many run can be said once every one has a row. Another account's are told of by themselves.
    @Test func `the sessions are all there once the pass is over and each has its row`() throws {
        #expect(Self.goingOn().hasEvery && Self.goingOn(inOtherAccounts: 1).hasEvery)
        #expect(try Self.goingOn(Self.listed()).hasEvery)
        #expect(!Self.goingOn(firstPassEnded: false).hasEvery && !Self.goingOn(notStored: 1).hasEvery)
        #expect(!Self.goingOn(.unknown(.notReported)).hasEvery && !Self.goingOn(.unknown(.notCovered)).hasEvery)
    }

    /// A page asks again soon only for what a later answer can bring. Where not all that is stored could be read, or
    /// where the service never started, none may, and the page has its minute.
    @Test func `what may soon be otherwise is asked for again soon`() {
        let soon = [
            Self.goingOn(firstPassEnded: false), Self.goingOn(notStored: 1), Self.goingOn(.unknown(.notReported)),
            Self.goingOn(.unknown(.notReported), hasStopped: true), Self.goingOn(notStored: 1, inOtherAccounts: 1),
        ]
        #expect(soon.map(\.mayChangeSoon) == soon.map { _ in true })
        let later = [
            Self.goingOn(), Self.goingOn(inOtherAccounts: 1), Self.goingOn(notStored: 1, areAllRowsRead: false),
            Self.goingOn(.unknown(.notCovered)), Self.goingOn(.unknown(.notCovered), firstPassEnded: false),
        ]
        #expect(later.map(\.mayChangeSoon) == later.map { _ in false })
    }

    // MARK: - The words

    /// A notice's words, in place of the rows, in one line with no row above it, and under rows.
    struct Words {
        let notice: AgentsNotice
        let heading: String
        let detail: String?
        var alone: String?
        let underRows: [String]
    }

    static func words() throws -> [Words] {
        let (one, two) = try (AgentsNotice.count(1), AgentsNotice.count(2))
        return [
            Words(
                notice: .cannotTell,
                heading: "Sight can't tell right now which agents are running.",
                detail: "Sight has stopped seeing what runs. It tries again by itself.",
                underRows: ["Sight can't tell right now which agents are running."]
            ),
            Words(
                notice: .stillLooking,
                heading: "Sight is still looking for agents.",
                detail: "Sight is checking what runs. Agents show here as it finds them.",
                underRows: ["Sight is still looking, so there may be more."]
            ),
            Words(
                notice: .notListedYet(one),
                heading: "An agent is running that isn't listed yet.",
                detail: "It usually shows here within a minute.",
                underRows: ["1 more is running that isn't listed yet."]
            ),
            Words(
                notice: .notListedYet(two),
                heading: "2 agents are running that aren't listed yet.",
                detail: "They usually show here within a minute.",
                underRows: ["2 more are running that aren't listed yet."]
            ),
            Words(
                notice: .notListed(one),
                heading: "An agent is running that isn't listed.",
                detail: nil,
                underRows: ["An agent is running that isn't listed."]
            ),
            Words(
                notice: .notListed(two),
                heading: "2 agents are running that aren't listed.",
                detail: nil,
                underRows: ["2 agents are running that aren't listed."]
            ),
        ]
    }

    static func wordsOfOtherAccounts() throws -> [Words] {
        let (one, two) = try (AgentsNotice.count(1), AgentsNotice.count(2))
        return [
            Words(
                notice: .inAnotherAccount(one),
                heading: "No agents found in your account.",
                detail: "1 agent is running in another account on this Mac. Sight lists only yours.",
                alone: "1 agent is running in another account on this Mac. Sight lists only yours.",
                underRows: ["1 more is running in another account on this Mac."]
            ),
            Words(
                notice: .inAnotherAccount(two),
                heading: "No agents found in your account.",
                detail: "2 agents are running in other accounts on this Mac. Sight lists only yours.",
                alone: "2 agents are running in other accounts on this Mac. Sight lists only yours.",
                underRows: ["2 more are running in other accounts on this Mac."]
            ),
        ]
    }

    @Test func `the words of each, in place of the rows and under them`() throws {
        for words in try Self.words() + Self.wordsOfOtherAccounts() {
            #expect(words.notice.heading.text == words.heading)
            #expect(words.notice.detail?.text == words.detail)
            #expect(words.notice.alone.text == words.alone ?? words.heading)
            #expect(words.notice.underRows.map(\.text) == words.underRows)
            #expect(words.notice.caption == nil)
        }
    }

    // MARK: - The line of Glance and the Now page

    @Test func `under rows, what the day lacks comes first, and every reason after it`() throws {
        let lacks = Sentence(body: "Lacks.")
        let notices = try Self.notices(Self.goingOn(
            Self.listed(), notStored: 1, inOtherAccounts: 2, firstPassEnded: false
        ))
        #expect(Sentence.activeRunsNotice(notices, lacks: lacks, listsRows: true)?.text
            == "Lacks. Sight is still looking, so there may be more. 1 more is running that isn't listed yet. "
            + "2 more are running in other accounts on this Mac.")
        #expect(Sentence.activeRunsNotice([], lacks: lacks, listsRows: true) == lacks)
        #expect(Sentence.activeRunsNotice([], lacks: nil, listsRows: true) == nil)
    }

    /// With no row the first reason stands in place of them. That there is none is the list's to say, and so is what
    /// possible agents need.
    @Test func `with no row, the reason that claims least comes before what the day lacks`() throws {
        let lacks = Sentence(body: "Lacks.")
        let notices = Self.notices(Self.goingOn(notStored: 1, inOtherAccounts: 1, firstPassEnded: false))
        #expect(Sentence.activeRunsNotice(notices, lacks: lacks, listsRows: false)?.text
            == "Sight is still looking for agents. Lacks.")
        let elsewhere = try AgentsNotice.inAnotherAccount(AgentsNotice.count(1))
        #expect(Sentence.activeRunsNotice([elsewhere], lacks: nil, listsRows: false)?.text
            == "1 agent is running in another account on this Mac. Sight lists only yours.")
        let network = AgentsNotice.possibleAgentsNeedNetworkVisibility
        #expect(Sentence.activeRunsNotice([.empty, network], lacks: nil, listsRows: false) == nil)
        #expect(Sentence.activeRunsNotice([.empty, network], lacks: lacks, listsRows: false) == lacks)
        #expect(Sentence.activeRunsNotice([network], lacks: nil, listsRows: true) == nil)
    }
}
