// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// How a place's words become the card's row (views.md §15.4): each part one to one, with nothing worded, counted or
/// dropped on the way.
@Suite(.hangCeiling)
@MainActor
struct NetworkRowMappingTests {
    /// The sample day at 10:02 as the ledger has it.
    static func day() throws -> LedgerDay {
        let scenario = ActivityDemoTests.scenario
        var ledger = DestinationLedger(start: scenario.dayStart)
        try ledger.apply(ActivityDemoTests.activity().inputs(through: scenario.now))
        return ledger.day(at: scenario.now)
    }

    static func rows() throws -> [(words: DestinationRow, row: NetworkRow)] {
        let context = ActivityDemoTests.context
        return try LedgerFold(day(), context: context).all.map { entry in
            let words = DestinationRow(entry, context: context)
            return (words, NetworkRow(words, id: NetworkRow.Identity("1")))
        }
    }

    /// The words a cell draws.
    nonisolated static func drawn(_ cell: ActivityCellText?) -> String? {
        cell.map { String($0.text.characters) }
    }

    // MARK: Each part

    /// "Not named yet" is a session's page's alone (views.md §14.9).
    @Test func `every group has a kind of its own, and only the person's own services have no group yet`() {
        let kinds = LedgerGroup.allCases.map { NetworkGroup($0).kind }
        #expect(Set(kinds).count == LedgerGroup.allCases.count)
        #expect(Set(NetworkGroup.Kind.allCases).subtracting(kinds) == [.ownServices, .notNamed])
        #expect(NetworkGroup(SessionGroup.notNamed).kind == .notNamed)
        #expect(LedgerGroup.allCases.allSatisfy { NetworkGroup($0).title == $0.title && !$0.title.isEmpty })
        #expect(NetworkGroup(.browsers).kind == .browsers && NetworkGroup(.notKept).kind == .notKept)
        #expect(NetworkGroup(.otherServices).kind == .otherServices && NetworkGroup(.thisMac).kind == .thisMac)
        #expect(NetworkGroup(.unrecognized).kind == .unrecognized)
    }

    /// Held and then answered in a way that is not known is drawn as Held, and its word says the rest. A place with
    /// nothing decided is Seen only. No status but those two pairs shares a look with another.
    @Test func `every verdict's word has its look`() {
        let looks: [VerdictWord: NetworkStatus] = [
            .inScope: .inScope, .allowed: .allowed, .new: .new, .noted: .noted, .held: .held,
            .heldAnswerNotKnown: .held, .stopped: .stopped, .stoppedByYou: .stoppedByYou, .notDecided: .seenOnly,
            .notAConnection: .seenOnly,
        ]
        for word in VerdictWord.allCases {
            #expect(NetworkStatus(word) == looks[word], "\(word)")
        }
        #expect(Set(looks.values) == Set(NetworkStatus.allCases))
    }

    @Test func `every kind of amount and of line keeps its kind`() {
        let amounts = LedgerAmountCell.Kind.allCases.map(NetworkAmount.Kind.init)
        #expect(amounts == [.exact, .atLeast, .notKnown, .nothingSent])
        let contents = DestinationRow.Content.allCases.map(NetworkRow.Content.init)
        #expect(contents == [.words, .host, .address])
    }

    /// What is not kept says why on its second line, which a service's one line would cut. The sample day has the
    /// browsers' row and no other of the kind.
    @Test func `browsers, what is not kept and the unrecognized have two lines, and every other group one`() {
        let places = LedgerGroup.allCases.filter { NetworkRow.Form($0) == .place }
        #expect(places == [.browsers, .notKept, .unrecognized])
    }

    // MARK: The sample day

    @Test func `every row of the sample day says what the ledger's words say`() throws {
        let rows = try Self.rows()
        #expect(rows.count == 28)
        for (words, row) in rows {
            #expect(Self.drawn(row.title) == words.title.sentence.reading(.styled).text)
            #expect(row.title.spoken == words.title.sentence.reading(.plain).text)
            #expect(Self.drawn(row.detail) == words.detail?.sentence.reading(.styled).text)
            #expect(row.detail?.spoken == words.detail?.sentence.reading(.plain).text)
            #expect(row.group.title == words.group.title)
            #expect(row.users.spoken == words.users.text.reading(.plain).text)
            #expect(row.data.text == words.data.text)
            #expect(row.firstSeen == words.firstSeen.text)
            #expect(row.statusText == words.status.text)
        }
    }

    /// A service and this Mac stand on one line, everything else on two; and a host and an address are set in the data
    /// type, which wraps and is never cut.
    @Test func `a row's form and types follow from what it is`() throws {
        for (words, row) in try Self.rows() {
            let isPlace = [LedgerGroup.browsers, .notKept, .unrecognized].contains(words.group)
            #expect(row.form == (isPlace ? .place : .service))
            #expect(row.titleContent == NetworkRow.Content(words.title.content))
            #expect(row.detailContent == words.detail.map { NetworkRow.Content($0.content) } ?? .words)
        }
        let rows = try Self.rows().map(\.row)
        #expect(rows.contains { $0.titleContent == .host && $0.detailContent == .words })
        #expect(rows.contains { $0.titleContent == .words && $0.detailContent == .address })
        #expect(rows.count { $0.form == .service } == 8)
    }

    /// Another account's program is not named: the row says "Not known" and has no mark, and no count of its programs
    /// either, though the ledger counts its connections (`../decisions.md` #62 a).
    @Test func `another account's row has no mark and no count`() throws {
        let row = try #require(Self.rows().first { $0.words.place.account == .another }?.row)
        #expect(row.users.actors.isEmpty && row.users.more == 0 && !row.users.isAtLeast)
        #expect(row.users.spoken == "Not known")
        #expect(row.status == .seenOnly && row.group.kind == .unrecognized)
    }

    /// Each user has the mark of its kind, in the ledger's order: Cursor, between Codex and Claude Code, an app's.
    @Test func `the users of a row have their marks`() throws {
        let rows = try Self.rows()
        let github = try #require(rows.first { Self.drawn($0.row.title) == "GitHub" }?.row)
        #expect(github.users.actors == [.agent, .other, .agent] && github.users.more == 0)
        let gmail = try #require(rows.first { Self.drawn($0.row.title) == "Gmail" }?.row)
        #expect(gmail.users.actors == [.bot, .other] && gmail.users.spoken == "OpenClaw and Mail")
    }

    /// VoiceOver cannot set a name apart by its style, so it gets the reading that puts a name of several words in
    /// quotation marks.
    @Test func `the users are read out in the plain reading`() throws {
        let app = try Subject(
            id: ActorID(rawValue: UUID()), session: nil, kind: .app, name: .observed(ObservedString("Zed and Bob")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
        let now = ActivityDemoTests.scenario.now
        let user = LedgerUser(subject: app, connections: 1, firstSeen: now, lastSeen: now, isOpenNow: true)
        let words = DestinationUsers(
            LedgerUsers(named: [user], leftOut: 0), context: ActivityDemoTests.context
        )
        #expect(words.text.reading(.styled).text == "Zed and Bob")
        #expect(NetworkRow.Users(words).spoken == "\u{201C}Zed and Bob\u{201D}")
    }

    // MARK: Users the ledger did not list

    /// Past the most users a place lists, the ledger counts the connections of the rest and not how many made them. So
    /// the number beside the marks is the least there may be, the same one the row's own words give.
    @Test(arguments: [(1, 1), (2, 1), (3, 2), (4, 3), (32, 31)])
    func `users the ledger did not list are counted as at least that many`(listed: Int, rest: Int) throws {
        let users = try NetworkRow.Users(Self.users(listed, leftOut: 7))
        #expect(users.actors.count == listed && users.isAtLeast)
        #expect(users.shown.rest == rest && users.shown.marks.count == min(listed, 2))
        #expect(users.spoken.hasSuffix(" and at least \(rest) more"), "\(users.spoken)")
        let drawn = NetworkUsersCell.count(rest, isAtLeast: users.isAtLeast, ActivityDemoTests.formatter)
        #expect(drawn == "\(rest)+")
    }

    /// With every user listed the number is exact, and past four of them the words give the same one.
    @Test(arguments: [(1, 0), (3, 0), (4, 2), (5, 3), (32, 30)])
    func `users the ledger listed are counted as they are`(listed: Int, rest: Int) throws {
        let users = try NetworkRow.Users(Self.users(listed, leftOut: 0))
        #expect(users.actors.count == listed && users.more == 0 && !users.isAtLeast)
        #expect(users.shown.rest == rest)
        #expect(users.spoken.hasSuffix(" and \(rest) more") == (listed > 4), "\(users.spoken)")
    }

    /// As many users of one place as asked for, and connections by others the ledger did not list.
    static func users(_ count: Int, leftOut: Int) throws -> DestinationUsers {
        let user = try #require(day().entries.flatMap(\.users.named).first { $0.subject.kind == .agent })
        return DestinationUsers(
            LedgerUsers(named: Array(repeating: user, count: count), leftOut: leftOut),
            context: ActivityDemoTests.context
        )
    }
}
