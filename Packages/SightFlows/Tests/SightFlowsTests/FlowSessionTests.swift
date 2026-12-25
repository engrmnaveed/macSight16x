// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Sessions, processes' exits and stored runs: each value refuses what the store could not keep.
@Suite("Sessions, exits and stored runs")
struct FlowSessionTests {
    static let sessionID = SessionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!)
    static let outerID = SessionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!)
    static let actorID = ActorID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
    static let outerRoot = SessionRoot(
        process: ProcessKey(pid: 3000, startMicroseconds: 1_799_997_000_000_000),
        agent: AgentKey(rawValue: "outer-agent"),
        rule: .executablePath
    )

    @Test func `a session's fact reads from its columns: exactly one of a value, none and a reason`() throws {
        #expect(try FlowSessionFact(value: 7, isAbsent: false, unknownCode: nil) == .known(7))
        #expect(try FlowSessionFact<Int>(value: nil, isAbsent: true, unknownCode: nil) == .absent)
        #expect(try FlowSessionFact<Int>(value: nil, isAbsent: false, unknownCode: 3) == .unknown(.notKept))
        for (value, code) in [(nil, nil), (7, 1)] as [(Int?, Int64?)] {
            #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
                try FlowSessionFact(value: value, isAbsent: false, unknownCode: code)
            })
        }
        for (value, code) in [(7, nil), (nil, 2), (7, 3)] as [(Int?, Int64?)] {
            #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
                try FlowSessionFact(value: value, isAbsent: true, unknownCode: code)
            })
        }
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in
            try FlowSessionFact<Int>(value: nil, isAbsent: false, unknownCode: 4)
        })
        for fact in [FlowSessionFact.known(7), .absent, .unknown(.notCovered), .unknown(.notReported)] {
            #expect(try FlowSessionFact(
                value: fact.value,
                isAbsent: fact.isAbsent,
                unknownCode: fact.unknownCode?.code
            ) == fact)
        }
    }

    @Test func `a project has an identifier, a path or both`() throws {
        let id = ProjectID(rawValue: Self.sessionID.rawValue)
        _ = try FlowProject(id: id, path: Fixture.appPath)
        _ = try FlowProject(id: id, path: nil)
        _ = try FlowProject(id: nil, path: Fixture.appPath)
        #expect(Fixture.refuses(.projectIsEmpty) { () throws(FlowValueRefusal) in
            try FlowProject(id: nil, path: nil)
        })
    }

    @Test func `a session's actor is its agent, by the bytes of its key`() throws {
        _ = try Fixture.session()
        let others: [AttributedActor] = [
            .session(Self.outerRoot), .app(bundlePath: Fixture.appPath), .system, .notKnown(.notReported),
        ]
        for other in others {
            #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
                try Fixture.session(actor: FlowActor(of: other, sessionKind: .agent))
            })
        }
        let composed = FlowActor(of: .session(Fixture.composedRoot), sessionKind: .agent)
        _ = try Fixture.session(root: Fixture.composedRoot, actor: composed)
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try Fixture.session(root: Fixture.decomposedRoot, actor: composed)
        })
    }

    @Test func `a session's kind is its actor's`() throws {
        #expect(try Fixture.session().kind == .agent)
        let bot = FlowActor(of: .session(Fixture.root), sessionKind: .bot)
        #expect(try Fixture.session(actor: bot).kind == .bot)
    }

    @Test func `a session is never inside itself, and its times and pids are ones the store keeps`() throws {
        _ = try Fixture.session(outer: Self.outerRoot)
        #expect(Fixture.refuses(.sessionInsideItself) { () throws(FlowValueRefusal) in
            try Fixture.session(outer: Fixture.root)
        })
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try Fixture.session(firstSeen: Date(timeIntervalSince1970: .nan))
        })
        let below = SessionRoot(
            process: ProcessKey(pid: -1, startMicroseconds: 0),
            agent: Fixture.agentKey,
            rule: .codeSignature
        )
        #expect(Fixture.refuses(.negativeProcessID) { () throws(FlowValueRefusal) in
            try Fixture.session(root: below)
        })
        #expect(Fixture.refuses(.negativeProcessID) { () throws(FlowValueRefusal) in
            try Fixture.session(outer: below)
        })
    }

    @Test func `a host's name that was cut is refused, since the store keeps no mark beside it`() throws {
        let whole = ObservedString(String(repeating: "n", count: ObservedString.byteLimit))
        _ = try Fixture.session(hostName: .known(whole))
        let cut = ObservedString(String(repeating: "n", count: ObservedString.byteLimit + 1))
        #expect(Fixture.refuses(.hostNameCut) { () throws(FlowValueRefusal) in
            try Fixture.session(hostName: .known(cut))
        })
    }

    @Test func `a session is found gone no earlier than it was last seen`() throws {
        let end = try FlowSessionEnd(lastSeen: Fixture.time(5), foundGone: Fixture.time(5), isExact: true)
        _ = try Fixture.session(firstSeen: Fixture.time(9), end: end)
        #expect(Fixture.refuses(.endBeforeLastSeen) { () throws(FlowValueRefusal) in
            try FlowSessionEnd(lastSeen: Fixture.time(5), foundGone: Fixture.time(4), isExact: false)
        })
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowSessionEnd(
                lastSeen: Fixture.time(5),
                foundGone: Date(timeIntervalSince1970: .infinity),
                isExact: false
            )
        })
    }

    @Test func `a session's record names its outer session by identifier exactly when the session has one`() throws {
        let inside = try Fixture.session(outer: Self.outerRoot)
        let alone = try Fixture.session()
        _ = try FlowSessionRecord(id: Self.sessionID, actorID: Self.actorID, outerID: Self.outerID, session: inside)
        _ = try FlowSessionRecord(id: Self.sessionID, actorID: Self.actorID, outerID: nil, session: alone)
        for (outerID, session) in [(Self.outerID, alone), (nil, inside)] as [(SessionID?, FlowSession)] {
            #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
                try FlowSessionRecord(id: Self.sessionID, actorID: Self.actorID, outerID: outerID, session: session)
            })
        }
        #expect(Fixture.refuses(.sessionInsideItself) { () throws(FlowValueRefusal) in
            try FlowSessionRecord(id: Self.sessionID, actorID: Self.actorID, outerID: Self.sessionID, session: inside)
        })
    }

    @Test func `an exit has a finite time and a pid of at least zero`() throws {
        _ = try FlowProcessExit(process: Fixture.processKey, time: Fixture.time(3), isExact: false)
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowProcessExit(
                process: Fixture.processKey,
                time: Date(timeIntervalSince1970: -.infinity),
                isExact: false
            )
        })
        #expect(Fixture.refuses(.negativeProcessID) { () throws(FlowValueRefusal) in
            try FlowProcessExit(
                process: ProcessKey(pid: -4, startMicroseconds: 0),
                time: Fixture.time(3),
                isExact: true
            )
        })
    }

    @Test func `a batch is empty only when it holds nothing of any kind`() throws {
        #expect(FlowBatch().isEmpty)
        #expect(try !FlowBatch(sessions: [Fixture.session()]).isEmpty)
        #expect(!FlowBatch(sessionsNotKept: [Fixture.root]).isEmpty)
        let exit = try FlowProcessExit(process: Fixture.processKey, time: Fixture.time(3), isExact: false)
        #expect(!FlowBatch(exits: [exit]).isEmpty)
        #expect(try !FlowBatch(changes: [.updated(Fixture.facts())]).isEmpty)
    }

    static func stored(readThrough: Double, latestLook: Double?) throws(FlowValueRefusal) -> FlowRunRecord {
        try FlowRunRecord(
            id: FlowRunID(rawValue: 7),
            run: FlowRun(
                capabilities: .sampling,
                started: Fixture.time(-60),
                streamOffset: 0,
                offsetSettled: true
            ),
            readThrough: Fixture.time(readThrough),
            latestLook: latestLook.map(Fixture.time),
            ended: nil
        )
    }

    @Test func `an open connection still sighted was last seen at the latest look, capped at what was read`() throws {
        let facts = try Fixture.facts(lastSeen: Fixture.time(5))
        #expect(try Self.stored(readThrough: 60, latestLook: 55).lastSeen(of: facts) == Fixture.time(55))
        #expect(try Self.stored(readThrough: 50, latestLook: 55).lastSeen(of: facts) == Fixture.time(50))
        #expect(try Self.stored(readThrough: 60, latestLook: 3).lastSeen(of: facts) == Fixture.time(5))
        #expect(try Self.stored(readThrough: 60, latestLook: nil).lastSeen(of: facts) == Fixture.time(5))
    }

    @Test func `a connection that ended, or that no look sees, keeps its stored last sighting`() throws {
        let run = try Self.stored(readThrough: 60, latestLook: 55)
        let end = try FlowEnd(time: Fixture.time(9), isExact: false, isInsideGap: false)
        for facts in try [
            Fixture.facts(lastSeen: Fixture.time(5), end: end),
            Fixture.facts(lastSeen: Fixture.time(5), sighted: false),
            Fixture.facts(lastSeen: Fixture.time(5), sighted: nil),
        ] {
            #expect(run.lastSeen(of: facts) == Fixture.time(5))
        }
        #expect(run.id == FlowRunID(rawValue: 7))
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try Self.stored(readThrough: -61, latestLook: nil)
        })
    }
}
