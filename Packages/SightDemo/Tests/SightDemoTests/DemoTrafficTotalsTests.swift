// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightNet
import Testing

/// The sample day's totals, which every screen that counts the day's traffic adds up: the copy guide's "Actors today"
/// (A3, B6), Claude Code's services (B7, B8) and the data of each service today (B9).
///
/// They are pinned as they stood before the day was reshaped to read as the copy guide's timeline (M2-11, third
/// piece), so that moving a connection in time, or marking one as the sampling provider sees it, never changes what any
/// of them adds up to: for each actor, for each destination, and for the whole day, the connections and the bytes each
/// way, as the stream demo mode's provider gives them reports them at 10:02.
///
/// Where Safari connected is not kept (decision 98), so its connections are counted together, apart from those the
/// other actors made to the same eight services. Neither an actor's totals nor the day's moved when that was decided.
///
/// aider, the possible agent, joined the day later (M2-12): three connections to Anthropic, 45,000 bytes sent and
/// 240,000 received. They are a row of its own, and all that Anthropic's totals and the day's gained.
///
/// What was Cursor's as an agent is now that of two: Claude Code's session in storefront-web and Cursor the app
/// (M2-41). No destination's totals nor the day's moved.
struct DemoTrafficTotalsTests {
    /// What some of the day's connections add up to.
    struct Total: Equatable, CustomTestStringConvertible {
        let connections: Int
        let sent: UInt64
        let received: UInt64

        init(_ connections: Int, sent: UInt64, received: UInt64) {
            self.connections = connections
            self.sent = sent
            self.received = received
        }

        var testDescription: String {
            "\(connections) connections, \(sent) bytes sent and \(received) received"
        }
    }

    /// What `connections` add up to. A connection whose counts are not known fails the test that asked.
    static func total(of connections: [ObservedConnection]) -> Total {
        var sent: UInt64 = 0
        var received: UInt64 = 0
        for connection in connections {
            guard case let .known(bytes) = connection.bytes else {
                Issue.record("a sample connection's counts are not known")
                continue
            }
            sent += bytes.sent
            received += bytes.received
        }
        return Total(connections.count, sent: sent, received: received)
    }

    /// A destination as the totals name it: its service, "Not recognized", or "Not kept".
    static func name(of connection: ObservedConnection) -> String {
        guard let destination = Day.scenario.destination(of: connection.id) else { return "no destination" }
        return destination.service ?? (destination.category == .notKept ? "Not kept" : "Not recognized")
    }

    @Test func `each actor's totals are as pinned`() {
        let scenario = Day.scenario
        var found: [String: Total] = [:]
        for actor in scenario.actors {
            let processes = Set(actor.processes)
            let connections = scenario.connections.filter { connection in
                guard case let .known(key) = connection.process else { return false }
                return processes.contains(key)
            }
            found[DemoScenarioTests.label(actor)] = Self.total(of: connections)
        }
        #expect(found == Self.byActor)
    }

    /// The row the frames draw for Cursor (A3, B1, B6): 6 services, 1.1 MB sent and 18 MB received, of 52 connections.
    @Test func `the session in storefront-web and Cursor add up to what Cursor's row had`() throws {
        let session = try #require(Self.byActor["Claude Code in storefront-web"])
        let cursor = try #require(Self.byActor["Cursor"])
        #expect(Self.sum([session, cursor]) == Total(52, sent: 1_110_000, received: 18_000_000))
        let actors = [
            DemoScenarioTests.actor(named: "Claude Code", in: "storefront-web"),
            DemoScenarioTests.actor(named: "Cursor"),
        ]
        let services = try actors.map { actor in
            try Set(DemoScenarioTests.connections(of: #require(actor)).map(Self.name))
        }
        #expect(services.map(\.count) == [5, 1] && services[0].isDisjoint(with: services[1]))
        #expect(services[1] == ["GitHub"])
        #expect(services[0].isSuperset(of: ["Anthropic", "npm"]))
    }

    static func sum(_ totals: [Total]) -> Total {
        totals.reduce(Total(0, sent: 0, received: 0)) {
            Total($0.connections + $1.connections, sent: $0.sent + $1.sent, received: $0.received + $1.received)
        }
    }

    @Test func `each destination's totals are as pinned`() {
        let found = Dictionary(grouping: Day.scenario.connections, by: Self.name).mapValues(Self.total)
        #expect(found == Self.byDestination)
    }

    @Test func `the day's totals are as pinned, and are the sum of each actor's and of each destination's`() {
        let day = Self.total(of: Day.scenario.connections)
        #expect(day == Self.wholeDay)
        for parts in [Array(Self.byActor.values), Array(Self.byDestination.values)] {
            #expect(Self.sum(parts) == day)
        }
    }

    // MARK: - The totals as they stood before the reshaping

    static let byActor: [String: Total] = [
        "Claude Code in acme-api": Total(217, sent: 3_412_000, received: 60_954_000),
        "Claude Code in storefront-web": Total(43, sent: 810_000, received: 8_500_000),
        "Cursor": Total(9, sent: 300_000, received: 9_500_000),
        "Codex in infra-scripts": Total(9, sent: 210_000, received: 2_300_000),
        "OpenClaw": Total(14, sent: 640_000, received: 4_800_000),
        "Safari": Total(8, sent: 2_000_000, received: 90_000_000),
        "Slack": Total(2, sent: 1_500_000, received: 30_000_000),
        "Mail": Total(3, sent: 1_000_000, received: 20_000_000),
        "Spotify": Total(2, sent: 200_000, received: 80_000_000),
        "Xcode": Total(3, sent: 500_000, received: 20_000_000),
        "Terminal": Total(0, sent: 0, received: 0),
        "macOS": Total(12, sent: 1_392_000, received: 33_000_000),
        "aider": Total(3, sent: 45000, received: 240_000),
    ]

    static let byDestination: [String: Total] = [
        "Acme staging": Total(12, sent: 180_000, received: 520_000),
        "Anthropic": Total(151, sent: 1_585_000, received: 11_440_000),
        "GitHub": Total(38, sent: 2_550_000, received: 25_500_000),
        "Gmail": Total(6, sent: 700_000, received: 13_000_000),
        "Not recognized": Total(1, sent: 0, received: 0),
        "npm": Total(51, sent: 270_000, received: 41_200_000),
        "Postgres on this Mac": Total(9, sent: 12000, received: 96000),
        "PyPI": Total(6, sent: 40000, received: 2_100_000),
        "Telegram": Total(3, sent: 300_000, received: 1_100_000),
        "Toolchain telemetry": Total(1, sent: 8000, received: 2000),
        // Safari's 8 connections, one to each of the eight services that follow, whose totals leave them out.
        "Not kept": Total(8, sent: 2_000_000, received: 90_000_000),
        "cdn.static-assets.example": Total(5, sent: 178_000, received: 3_056_000),
        "files.object-store.example": Total(5, sent: 178_000, received: 3_056_000),
        "certs.trust-check.example": Total(5, sent: 178_000, received: 3_056_000),
        "search.web-index.example": Total(3, sent: 138_000, received: 2_856_000),
        "images.media-host.example": Total(3, sent: 138_000, received: 2_856_000),
        "docs.reference-pages.example": Total(3, sent: 138_000, received: 2_856_000),
        "api.weather-feed.example": Total(2, sent: 136_000, received: 2_850_000),
        "video.stream-host.example": Total(1, sent: 116_000, received: 2_750_000),
        "api.team-chat.example": Total(2, sent: 866_000, received: 17_750_000),
        "files.chat-uploads.example": Total(2, sent: 866_000, received: 17_750_000),
        "imap.work-mail.example": Total(2, sent: 616_000, received: 12_750_000),
        "audio.music-cdn.example": Total(2, sent: 216_000, received: 42_750_000),
        "cache.audio-stream.example": Total(1, sent: 100_000, received: 40_000_000),
        "updates.devtools.example": Total(1, sent: 200_000, received: 8_000_000),
        "packages.code-index.example": Total(1, sent: 150_000, received: 6_000_000),
        "symbols.debug-store.example": Total(1, sent: 150_000, received: 6_000_000),
    ]

    static let wholeDay = Total(325, sent: 12_009_000, received: 359_294_000)
}
