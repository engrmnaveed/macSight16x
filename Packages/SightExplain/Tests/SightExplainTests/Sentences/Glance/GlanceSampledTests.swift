// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Glance's rows and the Now view's where connections are seen only by looking at intervals, as with no system
/// extension: a far end has an address and no name, a connection has no amount, and a short one can be missed
/// (`ProviderCapabilities.sampling`). Every row still has its words, and none claims a name, an amount or a whole
/// count, nor that anyone talks, works, is idle or is active (the lead's rulings N1 and N2 on M2-14).
struct GlanceSampledTests {
    /// A record as the sampling provider gives it, to an address, still open.
    static func looked(_ subject: Subject, _ last: UInt8) throws -> Record {
        try looked(subject, at: .ipv4(198, 51, 100, last))
    }

    static func looked(_ subject: Subject, at address: InternetAddress) throws -> Record {
        try looked(subject, to: Places.address(address, .notCovered))
    }

    static func looked(_ subject: Subject, to place: Destination) -> Record {
        Record(subject, place).with {
            $0.bytes = .unknown(.notCovered)
            $0.coverage = ProviderCapabilities.sampling.coverage
            $0.interval = ProviderCapabilities.sampling.interval
            $0.firstSeenIsStart = false
        }.open(at: 100)
    }

    /// The day of these, whose sources only look unless a test says otherwise.
    static func today(
        _ records: [Record],
        at moment: Double = 100,
        connections: AgentSessionReading.Connections = AgentsReading.knowsLooks
    ) throws -> ActorsToday {
        try ActorsToday(
            records.map { try $0.input } + [Marks.watermark(100)],
            dayStart: Clock.start,
            connections: connections,
            at: Clock.at(moment)
        )
    }

    /// The rows of these runs on a day whose connections were seen so.
    static func rows(
        _ runs: [AgentRun],
        _ records: [Record],
        in place: StatusSentence.Place,
        isOffline: Bool = false,
        at moment: Double = 100
    ) throws -> [ActiveRunRow] {
        let today = try today(records, at: moment)
        let listed = runs.map { ListedRun(run: $0, totals: today.actor($0.subject)?.totals, tellApart: nil) }
        return ActiveRuns(
            listed, today: today, isOfLooks: true, isOffline: isOffline, now: SampleTime.now, in: place,
            context: AgentsWords.context
        ).rows
    }

    /// The one row of an agent whose connections were seen so. No reading of such a day calls it working or idle
    /// (`OngoingSessionSeenTests`).
    static func row(
        _ records: [Record],
        in place: StatusSentence.Place,
        isOffline: Bool = false,
        at moment: Double = 100
    ) throws -> ActiveRunRow {
        let run = try Agents.run(#require(records.first).subject, activity: .notCovered)
        return try #require(rows([run], records, in: place, isOffline: isOffline, at: moment).first)
    }

    @Test func `an agent with a connection open is connected to its place, and several are counted`() throws {
        let agent = try Sessions.claudeCode()
        for (records, words) in try [
            ([Self.looked(agent, 10)], "Connected to 198.51.100.10"),
            ([Self.looked(agent, 10), Self.looked(agent, 11), Self.looked(agent, 12)], "Connected to 3 addresses"),
            ([Self.looked(agent, to: Agents.anthropic())], "Connected to Anthropic"),
            (
                [Self.looked(agent, at: .ipv4(192, 168, 1, 20))],
                "Connected to an address on a private network (192.168.1.20)"
            ),
        ] {
            #expect(try Self.row(records, in: .glance).line?.text == words)
            #expect(try Self.row(records, in: .window).line?.text == words + ".")
        }
    }

    /// Neither the line nor what Now says of the day counts a port of this Mac: it is no service, and no address.
    @Test func `a port of this Mac is counted nowhere, and the row never says that there is a service`() throws {
        let agent = try Sessions.claudeCode()
        let ports = [5432, 6379].map { Self.looked(agent, to: Places.thisMac($0)) }
        for (addresses, words) in [
            ([10, 11], ["Connected to 2 addresses", "At least 2 addresses"]),
            ([10], ["Connected to 198.51.100.10", "At least 1 address"]),
        ] as [([UInt8], [String])] {
            let records = try addresses.map { try Self.looked(agent, $0) } + ports
            let now = try Self.row(records, in: .window)
            #expect(try [Self.row(records, in: .glance).line, now.places].map { $0?.text } == words)
            #expect(now.line?.text == words[0] + ".")
        }
        #expect(try Self.row(ports, in: .glance).line?.text == "Connected to a program on this Mac")
        #expect(try Self.row(ports, in: .window).places == nil)
    }

    /// What its number says of itself is said open and closed, in the same words (the lead's ruling N9). Elsewhere an
    /// address stands alone.
    @Test func `an address of a local network has the same words in the open row and the closed one`() throws {
        let agent = try Sessions.claudeCode()
        for (address, words) in [
            (InternetAddress.ipv4(192, 168, 1, 20), "on a private network"),
            (.ipv4(169, 254, 7, 12), "on a local network"),
            (.ipv4(198, 51, 100, 10), nil),
        ] {
            let records = try [Self.looked(agent, at: address)]
            let place = try #require(TopPlacesTests.top(records, knowing: .looks).rows.first)
            #expect(place.detail?.sentence.text == words)
            let title = place.title.sentence.text
            let phrase = words.map { "an address \($0) (\(title))" } ?? title
            #expect(try Self.row(records, in: .glance).line?.text == "Connected to \(phrase)")
        }
    }

    /// The bot says its state in Glance and beside its name in Now, as on any day.
    @Test func `a bot is always on, and in Now connected to its place`() throws {
        let run = try AgentsGoldenTests.openClaw()
        let records = try [Self.looked(run.subject, 10)]
        #expect(try Self.rows([run], records, in: .glance).first?.line?.text == "Always on · 19 days")
        #expect(try Self.rows([run], records, in: .window).first?.line?.text == "Connected to 198.51.100.10.")
    }

    /// A look cannot know that an agent waits, and one at its prompt waits for nothing. So offline a row says what it
    /// says online with nothing open, and the header says that the Mac is offline.
    @Test func `offline nobody waits, and one connected to a program on this Mac still is`() throws {
        let agent = try Sessions.claudeCode()
        let away = try Self.looked(agent, 10)
        let closed = away.with { $0.end = 100 }
        let here = Self.looked(agent, to: Places.thisMac(5432))
        for (place, runs, connected) in [
            (StatusSentence.Place.glance, "Running for 50 min", "Connected to a program on this Mac"),
            (.window, "Running.", "Connected to a program on this Mac."),
        ] {
            let row = try Self.row([away], in: place, isOffline: true)
            #expect(row.line?.text == runs)
            #expect(try row.line == Self.row([closed], in: place).line, "as online with nothing open")
            #expect(try Self.row([away, here], in: place, isOffline: true).line?.text == connected)
        }
        let bot = try AgentsGoldenTests.openClaw()
        let its = try [Self.looked(bot.subject, 10)]
        #expect(try Self.rows([bot], its, in: .glance, isOffline: true).first?.line?.text == "Always on · 19 days")
        let inWindow = try #require(Self.rows([bot], its, in: .window, isOffline: true).first)
        #expect(inWindow.line == nil, "its state is beside its name")
    }

    /// Read less far than now, what was open may have closed. The button's words speak of the day and stay.
    @Test func `behind, it says how long it has run`() throws {
        let agent = try Sessions.claudeCode()
        let row = try Self.row([Self.looked(agent, 10)], in: .glance, at: 221)
        #expect(row.line?.text == "Running for 50 min")
        #expect(row.opens?.show.text == "Show what Claude Code was connected to")
    }

    /// What it reached is counted in addresses, and at least: a look can miss a short connection.
    @Test func `what an agent reached is addresses, and at least`() throws {
        let agent = try Sessions.claudeCode()
        let five = try (10 ..< 15).map { try Self.looked(agent, $0) }
        #expect(try Self.row(five, in: .window).places?.text == "At least 5 addresses")
        let button = try #require(try Self.row(five, in: .glance).opens)
        #expect(button.show.text == "Show what Claude Code was connected to")
        #expect(button.hide.text == "Hide what Claude Code was connected to")
    }

    /// As on any day: a project where two have one name, and a number where that is one too.
    @Test func `no two buttons have the same words`() throws {
        let runs = try ["acme-api", "acme-api", "storefront-web"].map { project in
            try Agents.run(
                Agents.observed("agent-a"), project: .named(ObservedString(project), parent: nil),
                activity: .notCovered
            )
        }
        let rows = try Self.rows(runs, runs.map { try Self.looked($0.subject, 10) }, in: .glance)
        #expect(Set(rows.compactMap(\.opens?.show.text)) == [
            "Show what agent-a was connected to in acme-api, 1 of 2",
            "Show what agent-a was connected to in acme-api, 2 of 2",
            "Show what agent-a was connected to in storefront-web",
        ])
        #expect(Set(rows.compactMap(\.opens?.hide.text)).count == 3)
    }

    /// No place has an amount, so none is said, and none is 0. The three that show had the most connections.
    @Test func `each place has a row with no amount, and the line counts the others`() throws {
        let agent = try Sessions.claudeCode()
        let records = try [13, 11, 14, 14, 14, 10, 12, 12].map { try Self.looked(agent, $0) }
        let top = try TopPlacesTests.top(records, knowing: .looks)
        #expect(TopPlacesTests.titles(top) == ["198.51.100.14", "198.51.100.12", "198.51.100.10"])
        for row in top.rows {
            #expect(row.detail == nil)
            #expect(row.received == nil && row.sent == nil && row.spoken == nil && row.amount == nil)
        }
        #expect(top.more?.text == "At least 2 more addresses in Agents")
    }

    /// The picture of such a day (`glance-actors-sampled`) is of a state that the words give: two agents, one with
    /// connections open and one with none, and three places with a line for the rest.
    @Test func `the picture of such a day has these words`() throws {
        let agent = try Sessions.claudeCode()
        let long = InternetAddress.ipv6(high: 0x2001_0DB8_85A3_12F4, low: 0x9C1E_8A2E_0370_7334)
        let records = try [10, 10, 10, 12, 13, 14].map { try Self.looked(agent, $0) }
        let top = try TopPlacesTests.top(
            records + [long, long].map { try Self.looked(agent, at: $0) }, knowing: .looks
        )
        #expect(TopPlacesTests.titles(top) == [
            "198.51.100.10", "2001:db8:85a3:12f4:9c1e:8a2e:370:7334", "198.51.100.12",
        ])
        #expect(top.more?.text == "At least 2 more addresses in Agents")
        let claudeCode = try Agents.run(agent, activity: .notCovered)
        let codex = try Agents.run(
            Agents.observed("Codex"), start: .began(SampleTime.at(8, 5)), activity: .notCovered
        )
        let open = try [10, 12, 13].map { try Self.looked(agent, $0) }
        #expect(try Self.rows([claudeCode, codex], open, in: .glance).map { $0.line?.text } == [
            "Connected to 3 addresses", "Running for 1 h 57 min",
        ])
    }

    @Test func `what else is online is at least what the looks saw`() throws {
        let subjects = try AlsoOnlineTests.apps(3) + [Subjects.system()]
        let today = try Self.today(subjects.map { try Self.looked($0, 10) })
        #expect(AlsoOnlineTests.online(today)?.line.text == "At least 3 apps and macOS are also online.")
    }
}
