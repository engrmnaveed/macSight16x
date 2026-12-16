// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What the pipeline hands the store and a reader gets back: each value refuses what the tables' CHECKs refuse.
@Suite("Records and changes")
struct FlowRecordTests {
    let run = FlowRunID(rawValue: 7)
    let actorID = ActorID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!)
    let sessionID = SessionID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!)
    let unknownContact = try! FlowFirstContact(forActor: .unknown(.notReported), forMac: .unknown(.notReported))

    @Test func `never new for this Mac but not new for the actor`() throws {
        _ = try FlowFirstContact(forActor: .known(true), forMac: .known(true))
        _ = try FlowFirstContact(forActor: .known(true), forMac: .known(false))
        _ = try FlowFirstContact(forActor: .known(false), forMac: .known(false))
        #expect(Fixture.refuses(.newForMacNotForActor) { () throws(FlowValueRefusal) in
            try FlowFirstContact(forActor: .known(false), forMac: .known(true))
        })
    }

    @Test func `an opening's process facts are its connection's process`() throws {
        let facts = try Fixture.facts()
        let attribution = try Fixture.programAttribution()
        _ = try FlowOpening(run: run, facts: facts, attribution: attribution, destination: facts.destination)
        #expect(Fixture.refuses(.processDisagrees) { () throws(FlowValueRefusal) in
            try FlowOpening(
                run: run,
                facts: facts,
                attribution: Fixture.programAttribution(process: Fixture.process(Fixture.rootKey)),
                destination: facts.destination
            )
        })
        #expect(Fixture.refuses(.processDisagrees) { () throws(FlowValueRefusal) in
            try FlowOpening(
                run: run,
                facts: Fixture.facts(process: .unknown(.notReported)),
                attribution: Fixture.programAttribution(),
                destination: facts.destination
            )
        })
        let noProcess = try Fixture.facts(process: .unknown(.notReported))
        _ = try FlowOpening(
            run: run,
            facts: noProcess,
            attribution: Fixture.programAttribution(process: nil),
            destination: noProcess.destination
        )
    }

    @Test func `a far end not kept goes with the not-kept key, and the not-kept key with no far end`() throws {
        let kept = try Fixture.facts()
        let dropped = kept.farEndNotKept()
        let attribution = try Fixture.programAttribution()
        _ = try FlowOpening(run: run, facts: dropped, attribution: attribution, destination: .known(.notKept))
        for destination in [kept.destination, .unknown(.notReported), .unknown(.notKept)] {
            #expect(Fixture.refuses(.destinationDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
                try FlowOpening(run: run, facts: dropped, attribution: attribution, destination: destination)
            })
        }
        for destination in [FlowFact<DestinationKey>.known(.notKept), .unknown(.notKept)] {
            #expect(Fixture.refuses(.destinationDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
                try FlowOpening(run: run, facts: kept, attribution: attribution, destination: destination)
            })
        }
    }

    @Test func `a record names its session by the store's identifier exactly when its attribution names one`() throws {
        let facts = try Fixture.facts()
        _ = try record(facts: facts, sessionID: sessionID, attribution: Fixture.sessionAttribution())
        _ = try record(facts: facts, sessionID: nil, attribution: Fixture.programAttribution())
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try record(facts: facts, sessionID: nil, attribution: Fixture.sessionAttribution())
        })
        #expect(Fixture.refuses(.sessionDisagrees) { () throws(FlowValueRefusal) in
            try record(facts: facts, sessionID: sessionID, attribution: Fixture.programAttribution())
        })
    }

    @Test func `a record whose far end was not kept has no first contact and the not-kept key`() throws {
        let dropped = try Fixture.facts().farEndNotKept()
        let attribution = try Fixture.programAttribution()
        _ = try record(facts: dropped, attribution: attribution, destination: .known(.notKept))
        let contact = try FlowFirstContact(forActor: .known(true), forMac: .known(false))
        #expect(Fixture.refuses(.firstContactWithoutFarEnd) { () throws(FlowValueRefusal) in
            try record(facts: dropped, attribution: attribution, destination: .known(.notKept), firstContact: contact)
        })
        #expect(Fixture.refuses(.destinationDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
            try record(facts: Fixture.facts(), attribution: attribution, destination: .known(.notKept))
        })
    }

    @Test func `a revision is marked revised and is no longer provisional`() throws {
        let connection = try Fixture.facts().connection
        let revised = try FlowAttribution(
            process: Fixture.process(),
            actor: FlowActor(of: .session(Fixture.root), sessionKind: .agent),
            session: Fixture.root,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [.revised, .afterWait],
            tool: .namedByProcess
        )
        _ = try FlowRevision(connection: connection, attribution: revised)
        #expect(Fixture.refuses(.revisionNotMarked) { () throws(FlowValueRefusal) in
            try FlowRevision(connection: connection, attribution: Fixture.sessionAttribution())
        })
    }

    @Test func `an end inside a gap is the gap's end, not exact, its last sighting no later than its start`() throws {
        let connection = try Fixture.facts().connection
        let gap = try #require(ObservationGap(from: Fixture.time(10), to: Fixture.time(40), reason: .notRunning))
        let ended = try FlowEndInsideGap(
            connection: connection,
            gap: gap,
            bytes: .notReported,
            lastSeen: Fixture.time(10)
        )
        let end = try FlowEnd(time: Fixture.time(40), isExact: false, isInsideGap: true)
        #expect(ended.end == end)
        _ = try FlowEndInsideGap(connection: connection, gap: gap, bytes: .notCovered, lastSeen: nil)
        #expect(Fixture.refuses(.lastSeenAfterGapStart) { () throws(FlowValueRefusal) in
            try FlowEndInsideGap(connection: connection, gap: gap, bytes: .notReported, lastSeen: Fixture.time(10.5))
        })
    }

    @Test func `a run's times are never before it started`() throws {
        let flowRun = try runValue()
        _ = try FlowRunProgress(
            run: run,
            of: flowRun,
            readThrough: Fixture.time(0),
            latestLook: Fixture.time(0),
            ended: Fixture.time(0)
        )
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(run: run, of: flowRun, readThrough: Fixture.time(-1), latestLook: nil, ended: nil)
        })
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(
                run: run,
                of: flowRun,
                readThrough: Fixture.time(5),
                latestLook: Fixture.time(-0.5),
                ended: nil
            )
        })
        #expect(Fixture.refuses(.beforeRunStarted) { () throws(FlowValueRefusal) in
            try FlowRunProgress(
                run: run,
                of: flowRun,
                readThrough: Fixture.time(5),
                latestLook: nil,
                ended: Fixture.time(-9)
            )
        })
        let ahead = try FlowRunProgress(
            run: run,
            of: flowRun,
            readThrough: Fixture.time(5),
            latestLook: Fixture.time(6),
            ended: nil
        )
        #expect(ahead.latestLook == Fixture.time(6), "a look may be reported before its events are read")
    }

    @Test func `a run takes its table from the provider's capabilities`() throws {
        let capabilities = ProviderCapabilities.sampling
        let flowRun = try FlowRun(
            capabilities: capabilities,
            started: Fixture.time(0),
            streamOffset: 3.25,
            offsetSettled: false
        )
        #expect(flowRun.source == .sampling)
        #expect(flowRun.coverage == capabilities.coverage)
        #expect(flowRun.scope == capabilities.scope)
        #expect(flowRun.nameSources == capabilities.nameSources)
        #expect(flowRun.canEnforce == capabilities.canEnforce)
        #expect(Fixture.refuses(.timeNotFinite) { () throws(FlowValueRefusal) in
            try FlowRun(capabilities: capabilities, started: Fixture.time(0), streamOffset: .nan, offsetSettled: true)
        })
    }

    @Test func `a count's maximum is never below its latest value`() throws {
        _ = try CountReading(latest: .known(3), maximum: 7)
        _ = try CountReading(latest: .known(3), maximum: 3)
        _ = try CountReading(latest: .unknown(.notReported), maximum: 2)
        _ = try CountReading(latest: .unknown(.notReported), maximum: nil)
        #expect(Fixture.refuses(.maximumBelowLatest) { () throws(FlowValueRefusal) in
            try CountReading(latest: .known(3), maximum: 2)
        })
        #expect(Fixture.refuses(.maximumBelowLatest) { () throws(FlowValueRefusal) in
            try CountReading(latest: .known(3), maximum: nil)
        })
    }

    @Test func `a minute's coverage has an interval longer than zero, or none`() throws {
        let counts = try CountReading(latest: .known(0), maximum: 0)
        func reading(_ interval: Duration?) throws(FlowValueRefusal) -> CoverageReading {
            try CoverageReading(
                run: run,
                minute: 30_000_000,
                interval: interval,
                state: .looking,
                unreadable: counts,
                overLimit: counts,
                processesOverLimit: .known(0)
            )
        }
        _ = try reading(.seconds(5))
        _ = try reading(nil)
        #expect(Fixture.refuses(.intervalNotPositive) { () throws(FlowValueRefusal) in try reading(.zero) })
        #expect(Fixture.refuses(.intervalNotPositive) { () throws(FlowValueRefusal) in try reading(.seconds(-1)) })
    }

    func runValue() throws(FlowValueRefusal) -> FlowRun {
        try FlowRun(
            source: .sampling,
            started: Fixture.time(0),
            streamOffset: 0,
            offsetSettled: true,
            scope: .sameUser,
            coverage: ProviderCapabilities.sampling.coverage,
            nameSources: [],
            canEnforce: false
        )
    }

    func record(
        facts: FlowFacts,
        sessionID: SessionID? = nil,
        attribution: FlowAttribution,
        destination: FlowFact<DestinationKey>? = nil,
        firstContact: FlowFirstContact? = nil
    ) throws(FlowValueRefusal) -> FlowRecord {
        try FlowRecord(
            revision: 1,
            run: run,
            facts: facts,
            actorID: actorID,
            sessionID: sessionID,
            attribution: attribution,
            destination: destination ?? facts.destination,
            firstContact: firstContact ?? unknownContact
        )
    }
}
