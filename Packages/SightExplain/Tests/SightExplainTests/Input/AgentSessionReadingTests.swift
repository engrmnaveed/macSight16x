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
        closed: PastClosed? = nil,
        commands: AgentSessionReading.Commands = .notWatched,
        files: AgentSessionReading.Files = .notWatched,
        unkeptPlaces: UnkeptPlaces = .noReasonNow,
        hasUnreadable: Bool = false
    ) throws -> AgentSessionReading {
        try AgentSessionReading(
            inputs: records.map { try $0.input } + [Marks.watermark(3000)],
            dayStart: Clock.at(0),
            hasUnreadable: hasUnreadable,
            connectionsCountedSince: .known(Clock.at(0)),
            connections: connections,
            closed: closed,
            session: OngoingSession(
                subject: Sessions.claudeCode(), project: .none, start: .began(Clock.at(100)),
                activity: SessionActivity(covering: [.process]), exposure: .known(.none)
            ),
            commands: commands,
            files: files,
            unkeptPlaces: unkeptPlaces
        )
    }

    /// The connections a reading holds, in the order given.
    static func connections(_ reading: AgentSessionReading) -> [ConnectionActivity] {
        reading.inputs.compactMap { input in
            guard case let .connection(record) = input else { return nil }
            return record
        }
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

    // MARK: A session Sight treats as a browser

    /// That Sight keeps no place a browser connects to is a promise (`../decisions.md` #98), and the page does not lean
    /// on the store for it: it may not have cleared the session yet. All else of each connection is as it was.
    @Test(arguments: UnkeptPlaces.BrowserGround.allCases)
    func `a reading of a session treated as a browser holds nothing of where anything connected`(
        _ ground: UnkeptPlaces.BrowserGround
    ) throws {
        let other = try Sessions.service("Linear").with { $0.subject = try Actors.app("app-a") }
        let records = try [
            Sessions.service("GitHub"), SessionMarkTests.new("Sentry", at: 100), Sessions.record(Places.thisMac(5432)),
            SessionMarkTests.held(.keptStoppedByYou, at: 2000), Sessions.record(.notKept), other,
        ]
        let given = try Self.connections(Self.reading(records))
        let held = try Self.connections(Self.reading(records, unkeptPlaces: .treatedAsBrowser(ground)))
        #expect(held.count == records.count && given.count == records.count)
        for (record, whole) in zip(held, given) {
            #expect(record.destination == .notKept && record.remote == .unknown(.notReported))
            #expect(record.firstContact == .notKnown)
            #expect(record.id == whole.id && record.subject == whole.subject && record.tool == whole.tool)
            #expect(record.direction == whole.direction && record.bytes == whole.bytes)
            #expect(record.firstSeen == whole.firstSeen && record.firstSeenIsStart == whole.firstSeenIsStart)
            #expect(record.lastSeen == whole.lastSeen && record.end == whole.end)
            #expect(record.verdict == whole.verdict && record.reason == whole.reason && record.hold == whole.hold)
            #expect(record.coverage == whole.coverage && record.interval == whole.interval)
        }
    }

    @Test(arguments: [UnkeptPlaces.notToldInTime, .noReasonNow])
    func `a reading of any other session holds its places as given`(_ why: UnkeptPlaces) throws {
        let reading = try Self.reading([Sessions.service("GitHub"), Sessions.record(.notKept)], unkeptPlaces: why)
        let service = try LedgerWords.service("github", "GitHub", owner: "Owner", category: .codeHosting)
        #expect(Self.connections(reading).map(\.destination) == [service, .notKept])
    }

    /// The page then says why, and nothing of what the session was connected to: not even that it was to nothing.
    @Test(arguments: [PastClosed.clearing, .clearingFailed, .noRoom(needed: nil), .notReadable, .notOpened])
    func `a day that came without its connections has none, and they are not watched`(_ why: PastClosed) throws {
        let reading = try Self.reading([Sessions.service("GitHub")], closed: why)
        #expect(Self.connections(reading).isEmpty && reading.inputs.count == 1)
        #expect(reading.closed == why && reading.connections == .notWatched)
        let day = reading.day(at: Clock.at(3000))
        #expect(day.entries.isEmpty && reading.knowledge(of: day) == .looks)
        #expect(ListedDay(reading, at: Clock.at(3000)).closed == why)
    }

    @Test func `nothing of it is printed`() throws {
        let reading = try Self.reading([])
        #expect(String(describing: reading) == AgentSessionReading.placeholder)
        #expect(Mirror(reflecting: reading).children.isEmpty)
    }
}
