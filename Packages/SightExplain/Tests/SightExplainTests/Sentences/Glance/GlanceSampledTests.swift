// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Glance's rows and the Now view's where connections are seen only by looking at intervals, as with no system
/// extension: a far end has an address and no name, a connection has no amount, and a short one can be missed
/// (`ProviderCapabilities.sampling`). Every row still has its words, and none claims a name, an amount or a whole
/// count.
struct GlanceSampledTests {
    /// A record as the sampling provider gives it, to an address, still open.
    static func looked(_ subject: Subject, _ last: UInt8) throws -> Record {
        try looked(subject, at: .ipv4(198, 51, 100, last))
    }

    static func looked(_ subject: Subject, at address: InternetAddress) throws -> Record {
        try Record(subject, Places.address(address, .notCovered)).with {
            $0.bytes = .unknown(.notCovered)
            $0.coverage = ProviderCapabilities.sampling.coverage
            $0.interval = ProviderCapabilities.sampling.interval
            $0.firstSeenIsStart = false
        }.open(at: 100)
    }

    static func today(_ records: [Record]) throws -> ActorsToday {
        try ActorsToday(records.map { try $0.input } + [Marks.watermark(100)], dayStart: Clock.start, at: Clock.at(100))
    }

    /// The one row of an agent whose connections were seen so.
    static func row(_ records: [Record], in place: StatusSentence.Place) throws -> ActiveRunRow {
        let subject = try #require(records.first).subject
        let today = try today(records)
        let run = try Agents.run(subject)
        let listed = ListedRun(run: run, totals: today.actor(subject)?.totals, tellApart: nil)
        let runs = ActiveRuns(
            [listed], today: today, isOffline: false, now: SampleTime.now, in: place, context: AgentsWords.context
        )
        return try #require(runs.rows.first)
    }

    @Test func `an agent is talking to an address Sight can't name yet`() throws {
        let agent = try Sessions.claudeCode()
        let words = "Talking to an address Sight can't name yet (198.51.100.10)"
        #expect(try Self.row([Self.looked(agent, 10)], in: .glance).line?.text == words)
        #expect(try Self.row([Self.looked(agent, 10)], in: .window).line?.text == words + ".")
    }

    /// What it reached is counted in addresses, and at least: a look can miss a short connection.
    @Test func `what an agent reached is addresses, and at least`() throws {
        let agent = try Sessions.claudeCode()
        let five = try (10 ..< 15).map { try Self.looked(agent, $0) }
        #expect(try Self.row(five, in: .window).places?.text == "At least 5 addresses")
        #expect(try Self.row(five, in: .glance).opens?.show.text == "Show what Claude Code is talking to")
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

    /// The picture of such a day (`glance-actors-sampled`) is of a state that the words give: two agents, one with a
    /// connection open and one with none, and three places with a line for the rest.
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
        let codex = try Agents.run(
            Agents.observed("Codex"), start: .began(SampleTime.at(8, 5)), activity: .notCovered
        )
        let runs = try ActiveRuns(
            [ListedRun(run: codex, totals: nil, tellApart: nil)], today: Self.today([Self.looked(agent, 10)]),
            isOffline: false, now: SampleTime.now, in: .glance, context: AgentsWords.context
        )
        #expect(runs.rows.first?.line?.text == "Running for 1 h 57 min")
    }

    @Test func `what else is online is at least what the looks saw`() throws {
        let subjects = try AlsoOnlineTests.apps(3) + [Subjects.system()]
        let today = try Self.today(subjects.map { try Self.looked($0, 10) })
        #expect(AlsoOnlineTests.online(today)?.line.text == "At least 3 apps and macOS are also online.")
    }
}
