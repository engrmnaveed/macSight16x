// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the page of a session reads, and the one day of its ledger everything on the page is made from.
struct AgentSessionReadingTests {
    static func reading(
        _ records: [Record],
        connections: AgentSessionReading.Connections = .seen(Record.coverage(), areDecided: true),
        commands: AgentSessionReading.Commands = .notWatched,
        files: AgentSessionReading.Files = .notWatched
    ) throws -> AgentSessionReading {
        try AgentSessionReading(
            inputs: records.map { try $0.input } + [Marks.watermark(3000)],
            dayStart: Clock.at(0),
            connectionsCountedSince: .known(Clock.at(0)),
            connections: connections,
            session: OngoingSession(
                subject: Sessions.claudeCode(), project: .none, start: .began(Clock.at(100)),
                activity: SessionActivity(covering: [.process]), exposure: .known(.none)
            ),
            commands: commands,
            files: files,
            unkeptPlaces: .noReasonNow,
            isRecentInNetwork: false
        )
    }

    @Test func `its day is of the session alone, from when the session began`() throws {
        let other = try Sessions.service("Linear").with { $0.subject = try Actors.app("app-a") }
        let day = try Self.reading([Sessions.service("GitHub"), other]).day(at: Clock.at(3000))
        #expect(day.entries.count == 1)
        #expect(day.start == Clock.at(0) && day.coverage.time.from == Clock.at(100))
        #expect(day.scope.life?.start == .began(Clock.at(100)))
        #expect(day.coverage.moment == Clock.at(3000))
    }

    /// A session with no connection cannot say itself what a connection of it would show.
    @Test func `what its day can know is the sources' to say, and nothing where none is watched`() throws {
        func known(_ connections: AgentSessionReading.Connections) throws -> DayKnowledge {
            let reading = try Self.reading([], connections: connections)
            return reading.knowledge(of: reading.day(at: Clock.at(3000)))
        }
        let sampling = ProviderCapabilities.sampling
        let looks = AgentSessionReading.Connections.seen(sampling.coverage, areDecided: sampling.canEnforce)
        #expect(try known(looks) == .looks && looks.existence == .sampled)
        let told = AgentSessionReading.Connections.seen(Record.coverage(), areDecided: true)
        #expect(try known(told) == .everything && told.existence == .exact)
        #expect(try known(.seen(Record.coverage(), areDecided: false)).decisions == false)
        #expect(try known(.notWatched) == .looks && AgentSessionReading.Connections.notWatched.existence == nil)
    }

    @Test func `its commands and reads are of that day's time, and there are none where none are watched`() throws {
        let read = try SessionReadsTests.read(200)
        let reading = try Self.reading(
            [], commands: .began([Clock.at(50), Clock.at(150)], coverage: .exact),
            files: .read([read, SessionReadsTests.read(20)], coverage: .sampled)
        )
        let day = reading.day(at: Clock.at(3000))
        #expect(reading.commands(in: day)?.total == Figure(exactly: 1))
        #expect(reading.reads(in: day)?.reads == [read])
        #expect(reading.reads(in: day)?.total == Figure(counting: 1, weakest: .sampled))
        let unwatched = try Self.reading([])
        #expect(unwatched.commands(in: day) == nil && unwatched.reads(in: day) == nil)
    }

    @Test func `nothing of it is printed`() throws {
        let reading = try Self.reading([])
        #expect(String(describing: reading) == AgentSessionReading.placeholder)
        #expect(Mirror(reflecting: reading).children.isEmpty)
    }
}
