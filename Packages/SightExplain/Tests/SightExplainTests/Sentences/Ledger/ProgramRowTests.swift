// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The rows of a day shown by program, in words.
struct ProgramRowTests {
    typealias Sampled = LedgerSummarySampledTests

    static let browsers = "Sight doesn't keep what browsers are connected to."
    static let notTold = "Sight couldn't keep what this was connected to."
    static let morning = "3:04\u{202F}AM"

    /// The rows of a day, in the order of the list, and the row of this Mac.
    static func rows(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        limits: DestinationLedger.Limits = .standard,
        at moment: Double? = nil
    ) throws -> (rows: [ProgramRow], thisMac: ThisMacRow?) {
        let day = try Ledgers.day(of: records, and: others, limits: limits, at: moment)
        let turned = LedgerByProgram(day)
        return (
            turned.programs.map { ProgramRow($0, of: day, context: LedgerWords.context) },
            ThisMacRow(turned, of: day, context: LedgerWords.context)
        )
    }

    static func only(
        _ records: [Record],
        and others: [BurstGrouper.Input] = [],
        limits: DestinationLedger.Limits = .standard,
        at moment: Double? = nil
    ) throws -> ProgramRow {
        let rows = try rows(records, and: others, limits: limits, at: moment).rows
        return try #require(rows.count == 1 ? rows.first : nil, "\(rows.count) rows")
    }

    // MARK: The addresses

    @Test func `an app can have a web view and a connection Sight could not identify in time`() throws {
        let app = try Actors.app("Example Mail")
        let row = try Self.only([Record(app, .ofWebView), Record(app, .notKept)])
        #expect(row.notes.map(\.text) == [
            "This may be a web page, so Sight doesn't keep what it was connected to.", Self.notTold,
        ])
    }

    struct Count: Sendable, CustomTestStringConvertible {
        let addresses: Int
        let title: String?
        let lines: Int
        let closed: Int
        var more: String?
        var moreWhenOpened: String?

        var testDescription: String {
            "\(addresses) addresses"
        }
    }

    static let counts = [
        Count(addresses: 1, title: nil, lines: 1, closed: 1),
        Count(addresses: 2, title: "2 addresses", lines: 2, closed: 2),
        Count(addresses: 3, title: "3 addresses", lines: 3, closed: 3),
        // One line for one address would save nothing, so a row that opens leaves out two at least.
        Count(addresses: 4, title: "4 addresses", lines: 4, closed: 2, more: "2 more addresses"),
        Count(addresses: 38, title: "38 addresses", lines: 38, closed: 2, more: "36 more addresses"),
        Count(addresses: 100, title: "100 addresses", lines: 100, closed: 2, more: "98 more addresses"),
        Count(
            addresses: 101, title: "101 addresses", lines: 100, closed: 2, more: "99 more addresses",
            moreWhenOpened: "1 more address"
        ),
        Count(
            addresses: 214, title: "214 addresses", lines: 100, closed: 2, more: "212 more addresses",
            moreWhenOpened: "114 more addresses"
        ),
    ]

    @Test(arguments: counts)
    func `a row names up to three addresses, or the first two and how many more`(_ count: Count) throws {
        let row = try Self.only(Sampled.addresses(count.addresses, by: LedgerWords.claudeCode()))
        #expect(row.name.text == "Claude Code" && row.kind == .agent)
        #expect(row.title?.text == count.title)
        #expect(row.lines.count == count.lines && row.linesWhenClosed == count.closed)
        #expect(row.moreWhenClosed?.text == count.more && row.moreWhenOpened?.text == count.moreWhenOpened)
        #expect(row.lines.allSatisfy { $0.place.content == .address && $0.network == nil })
        #expect(row.lines.first?.place.sentence.text == "203.0.113.1")
        #expect(row.notes.isEmpty && row.lastSeen == Self.morning)
    }

    /// One address that may not be the only one says so, where one that is stands alone.
    @Test(arguments: [(1, "At least 1 address"), (3, "At least 3 addresses")])
    func `a count is at least where the day leaves a program or a place out`(_ count: Int, _ title: String) throws {
        let records = try Sampled.addresses(count, by: Actors.app("app-a"))
            + Sampled.addresses(count, by: Actors.app("app-b"))
        let rows = try Self.rows(records, limits: Ledgers.limits(users: 1)).rows
        #expect(rows.count == 1 && rows.first?.title?.text == title)
    }

    // MARK: A local network

    /// The number alone says it, and by the one question the timeline's sentences ask, so that the two agree.
    @Test(arguments: LocalAddressPhraseTests.local)
    func `an address of a local network has that beside it`(_ place: LocalAddressPhraseTests.Case) throws {
        let destination = try Places.address(place.address, .notCovered)
        let row = try Self.only([Sampled.record(LedgerWords.claudeCode(), destination)])
        let isLocal = place.phrase.hasPrefix("an address on a local network")
        #expect(row.lines.map { $0.network?.text } == [isLocal ? "On a local network" : "On a private network"])
        #expect(row.lines.first?.place.sentence.text == place.address.sentenceText)
    }

    @Test func `any other place has nothing beside it`() throws {
        let program = try LedgerWords.claudeCode()
        for address in LocalAddressPhraseTests.others {
            let row = try Self.only([Sampled.record(program, Places.address(address, .notCovered))])
            #expect(row.lines.count == 1 && row.lines.first?.network == nil, "\(address.sentenceText)")
        }
        let host = try Self.only([Sampled.record(program, Places.host("files.example"))])
        #expect(host.lines.map(\.place.content) == [.host] && host.lines.first?.network == nil)
    }

    // MARK: Places that are not kept

    struct NotKept: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var addresses = 0
        var ofBrowser = 0
        var notKept = 0
        /// How many of the addresses the row lists, where that is not all of them.
        var listed: Int?
        let title: String?
        let notes: [String]
    }

    static let notKept = [
        NotKept(testDescription: "a browser", ofBrowser: 3, title: "Not kept", notes: [browsers]),
        NotKept(testDescription: "not told in time", notKept: 2, title: "Not kept", notes: [notTold]),
        NotKept(
            testDescription: "a browser, not told in time at first", ofBrowser: 3, notKept: 1,
            title: "Not kept", notes: [browsers, "Sight couldn't keep the address of 1 connection."]
        ),
        NotKept(
            testDescription: "beside one address", addresses: 1, notKept: 2,
            title: nil, notes: ["Sight couldn't keep the addresses of 2 connections."]
        ),
        // Sight never lists where a browser connected, and that is no less so of what it saw before it knew.
        NotKept(
            testDescription: "found to be a browser after its first addresses", addresses: 2, ofBrowser: 1,
            listed: 0, title: "Not kept", notes: [browsers]
        ),
        NotKept(
            testDescription: "found to be a browser after one address", addresses: 1, ofBrowser: 1,
            listed: 0, title: "Not kept", notes: [browsers]
        ),
        NotKept(
            testDescription: "found to be a browser after more than a row shows", addresses: 120, ofBrowser: 1,
            notKept: 2, listed: 0,
            title: "Not kept", notes: [browsers, "Sight couldn't keep the addresses of 2 connections."]
        ),
    ]

    @Test(arguments: notKept)
    func `a place that is not kept is said, and never counted as an address`(_ row: NotKept) throws {
        let program = try Actors.app("app-a")
        let records = try Sampled.addresses(row.addresses, by: program)
            + (0 ..< row.ofBrowser).map { _ in Sampled.record(program, .ofBrowser) }
            + (0 ..< row.notKept).map { _ in Sampled.record(program, .notKept) }
        let words = try Self.only(records)
        #expect(words.title?.text == row.title)
        #expect(words.notes.map(\.text) == row.notes)
        let listed = row.listed ?? row.addresses
        #expect(words.lines.count == listed && words.linesWhenClosed == listed)
        #expect(words.moreWhenClosed == nil && words.moreWhenOpened == nil)
    }

    // MARK: Last seen

    /// The page says how far the connections were read, and "Now" beside that would say more than Sight knows.
    @Test(arguments: [(0.0, "Now"), (120, "Now"), (121, "3:05\u{202F}AM")])
    func `a program with a connection open is there now, while the day is read up to now`(
        _ since: Double,
        _ text: String
    ) throws {
        let program = try LedgerWords.claudeCode()
        let record = try Sampled.record(program, LedgerWords.address(1), at: 11000).open(at: 11100)
        let port = Sampled.record(program, Places.thisMac(5000), at: 11000).open(at: 11100)
        let rows = try Self.rows([record, port], and: [Marks.watermark(11100)], at: 11100 + since)
        #expect(rows.rows.map(\.lastSeen) == [text])
        #expect(rows.thisMac?.lastSeen == text)
    }

    /// The row is of every program that used a port, whichever stands first in it: "Now" while any of them is
    /// connected, and else when the last of them was.
    @Test(arguments: [
        (0, [11000.0, 11600], "Now"), (1, [11000, 11600], "Now"),
        (nil, [11000, 11600], "3:14\u{202F}AM"), (nil, [11600, 11000], "3:14\u{202F}AM"),
    ])
    func `this Mac's row was last seen when any of its programs was`(
        _ open: Int?,
        _ times: [Double],
        _ text: String
    ) throws {
        let programs = try [LedgerWords.claudeCode(), Actors.app("Mail")]
        let records = zip(programs, times).enumerated().map { place, seen in
            let record = Sampled.record(seen.0, Places.thisMac(5000), at: seen.1)
            return place == open ? record.open(at: 11700) : record
        }
        let thisMac = try #require(Self.rows(records, and: [Marks.watermark(11700)], at: 11700).thisMac)
        #expect(thisMac.users.text.text == "Claude Code and Mail" && thisMac.lastSeen == text)
    }

    // MARK: This Mac only

    @Test func `this Mac's ports are one row, with every program that used one`() throws {
        let programs = try [Actors.app("Mail"), LedgerWords.claudeCode(), Actors.app("Slack")]
        let records = programs.flatMap { Sampled.ports(2, by: $0) }
        let rows = try Self.rows(records)
        #expect(rows.rows.isEmpty)
        let thisMac = try #require(rows.thisMac)
        #expect(thisMac.title.text == "This Mac only" && thisMac.lastSeen == Self.morning)
        #expect(thisMac.users.named.first?.name.text == "Claude Code" && thisMac.users.named.count == 3)
        #expect(try Self.rows(Sampled.addresses(1, by: programs[0])).thisMac == nil)
    }

    struct Users: Sendable, CustomTestStringConvertible {
        let programs: Int
        let text: String

        var testDescription: String {
            "\(programs) programs"
        }
    }

    /// The names stand in the column of addresses, so the row has a sentence that says what they are. It says neither
    /// how many programs of this Mac they connected to nor that they connected nowhere else.
    @Test(arguments: [
        Users(programs: 1, text: "Claude Code"), Users(programs: 2, text: "Claude Code and app-1"),
        Users(programs: 3, text: "Claude Code, app-1, and app-2"),
        Users(programs: 5, text: "Claude Code, app-1, and 3 more"),
    ])
    func `this Mac's row has a sentence that says its names are not addresses`(_ users: Users) throws {
        let programs = try [LedgerWords.claudeCode()] + (1 ..< users.programs).map { try Actors.app("app-\($0)") }
        let elsewhere = try Sampled.addresses(2, by: programs[0])
        // Each a minute after the one before, since the order of those first seen at one moment is no fixed one.
        let ports = programs.enumerated().map { place, program in
            Sampled.record(program, Places.thisMac(5000), at: 11000 + Double(place) * 60)
        }
        let thisMac = try #require(Self.rows(elsewhere + ports).thisMac)
        #expect(thisMac.users.text.text == users.text)
        #expect(thisMac.sentence.text == "Connected to a program on this Mac: \(users.text).")
        for sentence in [thisMac.users.text, thisMac.sentence] {
            #expect(sentence.reading(.styled).names.count == (users.programs > 4 ? 2 : users.programs))
        }
    }

    // MARK: Names

    @Test func `a program left over from a session is a row of its own, and is not called the agent`() throws {
        let running = try LedgerWords.claudeCode()
        let leftOver = try Actors.agent(LedgerWords.agent, session: SessionID(), running: .known(false))
        let rows = try Self.rows(Sampled.addresses(2, by: running) + Sampled.addresses(1, by: leftOver)).rows
        #expect(rows.map(\.name.text) == ["Claude Code", "A program left over from Claude Code's session"])
    }

    /// The accent of a mark says "agent or bot", and a row whose name says "a program" has none. It stands among the
    /// agents all the same, before an app with more addresses: it is an agent's session that it came from.
    @Test(arguments: [
        (Observed.known(true), "Claude Code", Subject.Kind.agent),
        (.known(false), "A program left over from Claude Code's session", .program),
        (.unknown(.notCovered), "A program from Claude Code's session", .program),
    ])
    func `a row's mark is an agent's only where its name is the agent's`(
        _ running: Observed<Bool>,
        _ name: String,
        _ kind: Subject.Kind
    ) throws {
        let subject = try Actors.agent(LedgerWords.agent, session: SessionID(), running: running)
        let app = try Actors.app("app-a")
        let rows = try Self.rows(Sampled.addresses(1, by: subject) + Sampled.addresses(3, by: app)).rows
        #expect(rows.map(\.name.text) == [name, "app-a"] && rows.map(\.kind) == [kind, .app])
    }

    @Test(arguments: ConnectionRowNameTests.names)
    func `a hostile name stays in its own line, in both readings`(
        _ hostile: HostileNameSentenceTests.Hostile
    ) throws {
        let program = try Actors.app(hostile.text)
        let rows = try Self.rows(Sampled.addresses(1, by: program) + Sampled.ports(1, by: program))
        let row = try #require(rows.rows.first)
        let thisMac = try #require(rows.thisMac)
        for sentence in [row.name, thisMac.users.text, thisMac.sentence] {
            for kind in SentenceReading.Kind.allCases {
                let text = sentence.reading(kind).text
                #expect(Scalars.directionIsPaired(text) && !Scalars.hasControlOrBreak(text))
                #expect(!text.unicodeScalars.contains(where: NameMarker.isMarker))
            }
        }
        if hostile.text.count >= 6 {
            #expect(!String(describing: rows).contains(hostile.text))
        }
    }
}
