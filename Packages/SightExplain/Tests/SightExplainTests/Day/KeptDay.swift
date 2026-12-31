// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// Pages of who runs over a store and a session engine that a test has hold of. Each session of an agent has one
/// connection of its own, and there is one of a program that is nobody's session.
struct KeptDay {
    let store: DayStore
    let engine: MadeEngine
    let reader: AgentsReader

    var keeper: ActorsKeeper {
        reader.keeper
    }

    init(_ day: MadeDay, _ word: SessionSnapshot, names: DayNames = .made, partSize: Int = 2000) {
        store = DayStore(day)
        engine = MadeEngine(word)
        reader = Self.reader(store, engine, names: names, partSize: partSize)
    }

    /// A day with these sessions, each of which the engine says goes on.
    init(_ pids: [Int32], partSize: Int = 2000) throws {
        try self.init(
            Self.day(pids), Self.word(pids), partSize: partSize
        )
    }

    /// One more reader over the same store and engine, that was told nothing yet.
    static func reader(
        _ store: DayStore, _ engine: MadeEngine, names: DayNames = .made, partSize: Int = 2000
    ) -> AgentsReader {
        let days = DayPage.days(over: store, names: names, partSize: partSize)
        return AgentsReader(
            source: DaySource(
                browsers: .sampleDay,
                coverage: DayCoverage([.sampling]),
                tell: { try await days.tell(from: $0, at: $1) },
                state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
            ),
            running: RunningSessions(engine, personUserID: MadeMac.person)
        )
    }

    // MARK: - What the store has

    static func day(_ pids: [Int32], from start: Double = 0) throws -> MadeDay {
        var day = MadeDay()
        let run = try day.open(at: start, streamOffset: SessionsGoingOnTests.offset)
        for pid in pids {
            try add(pid, to: &day, in: run, at: start + 10)
        }
        try day.add(100, to: .address(9), in: run, at: start + 20)
        try day.read(run, through: start + 100)
        return day
    }

    /// Stores a session and its connection.
    static func add(
        _ pid: Int32, to day: inout MadeDay, in run: FlowRunID, at time: Double, maker: MadeDay.Maker? = nil
    ) throws {
        let maker = maker ?? .agent(SessionsGoingOnTests.root(pid))
        try day.add(Int(pid), by: maker, to: .address(Int(pid)), in: run, at: time)
        try day.sessions.append(MadeDay.row(
            of: SessionsGoingOnTests.root(pid), id: id(pid), firstSeen: time, signing: maker.signing
        ))
    }

    /// The identifier that the store has of a session, as its connections have it.
    static func id(_ pid: Int32) -> SessionID {
        SessionID(rawValue: MadeDay.uuid(of: Array("\(pid)".utf8)))
    }

    static func word(
        _ pids: [Int32], through: Double = 100, firstPassEnded: Bool = true
    ) throws -> SessionSnapshot {
        try SessionsGoingOnTests.snapshot(
            pids.map { try SessionsGoingOnTests.session($0) },
            observedThrough: Clock.at(through - SessionsGoingOnTests.offset),
            firstPassEnded: firstPassEnded
        )
    }
}

extension AgentsReader {
    /// The reading at a moment, which a test needs to be there.
    func read(at moment: Double) async throws -> AgentsReading {
        try #require(await reading(at: Clock.at(moment)))
    }
}

extension AgentsReading {
    /// The sessions listed, by the store's identifiers.
    var listed: [SessionID?] {
        sessions.map(\.subject.session)
    }

    /// What the day adds up to, asked for at a moment.
    func facts(at moment: Double) -> ActorsLedgerPropertyTests.Facts {
        ActorsLedgerPropertyTests.Facts(ListedDay(self, at: Clock.at(moment)).today)
    }
}
