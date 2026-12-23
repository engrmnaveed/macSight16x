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
        let other = FlowFact<DestinationKey>.known(.address(.ipv4(198, 51, 100, 1)))
        for destination in [FlowFact<DestinationKey>.known(.notKept), .unknown(.notKept), other] {
            #expect(Fixture.refuses(.destinationDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
                try FlowOpening(run: run, facts: kept, attribution: attribution, destination: destination)
            })
        }
    }

    @Test func `an opening is never a revision`() throws {
        let facts = try Fixture.facts()
        let revised = try FlowAttribution(
            process: Fixture.process(),
            actor: FlowActor(of: .program(path: Fixture.programPath), sessionKind: nil),
            rootProgram: nil,
            strength: .observed,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: [.revised],
            tool: .subjectItself
        )
        #expect(Fixture.refuses(.joinFlagsDisagree) { () throws(FlowValueRefusal) in
            try FlowOpening(run: run, facts: facts, attribution: revised, destination: facts.destination)
        })
    }

    @Test func `a record's revisions start at 1`() throws {
        let facts = try Fixture.facts()
        let attribution = try Fixture.programAttribution()
        _ = try record(facts: facts, attribution: attribution, revision: 1)
        for revision: Int64 in [0, -1, .min] {
            #expect(Fixture.refuses(.revisionNotPositive) { () throws(FlowValueRefusal) in
                try record(facts: facts, attribution: attribution, revision: revision)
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

    @Test func `a record whose far end was not kept has first contact not kept, both of them`() throws {
        let kept = try Fixture.facts()
        let dropped = kept.farEndNotKept()
        let attribution = try Fixture.programAttribution()
        _ = try record(facts: dropped, attribution: attribution, firstContact: Fixture.notKeptContact)
        let refused = try [
            FlowFirstContact(forActor: .known(true), forMac: .known(false)),
            FlowFirstContact(forActor: .known(true), forMac: .unknown(.notKept)),
            FlowFirstContact(forActor: .unknown(.notKept), forMac: .unknown(.notReported)),
            unknownContact,
        ]
        for contact in refused {
            #expect(Fixture.refuses(.firstContactDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
                try record(facts: dropped, attribution: attribution, firstContact: contact)
            })
        }
        for contact in [Fixture.notKeptContact, refused[2]] {
            #expect(Fixture.refuses(.firstContactDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
                try record(facts: kept, attribution: attribution, firstContact: contact)
            }, "not kept is no reason for a first contact when the far end was kept")
        }
        #expect(Fixture.refuses(.destinationDisagreesWithFarEnd) { () throws(FlowValueRefusal) in
            try record(facts: kept, attribution: attribution, destination: .known(.notKept))
        })
    }

    @Test func `a revision is marked revised and is no longer provisional`() throws {
        let connection = try Fixture.facts().connection
        let revised = try FlowAttribution(
            process: Fixture.process(),
            actor: FlowActor(of: .session(Fixture.root), sessionKind: .agent),
            rootProgram: Fixture.rootProgram,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [.revised, .afterWait],
            tool: .namedByProcess
        )
        for keepsFarEnd in [true, false] {
            let revision = try FlowRevision(connection: connection, attribution: revised, keepsFarEnd: keepsFarEnd)
            #expect(revision.keepsFarEnd == keepsFarEnd)
        }
        #expect(Fixture.refuses(.revisionNotMarked) { () throws(FlowValueRefusal) in
            try FlowRevision(connection: connection, attribution: Fixture.sessionAttribution(), keepsFarEnd: true)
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
        #expect(Fixture.refuses(.bytesReasonDoesNotFit) { () throws(FlowValueRefusal) in
            try FlowEndInsideGap(connection: connection, gap: gap, bytes: .notKept, lastSeen: nil)
        })
    }

    @Test func `only a start's gap and a resync's end a connection inside a gap`() throws {
        let connection = try Fixture.facts().connection
        for reason in GapReason.allCases {
            let gap = try #require(ObservationGap(from: Fixture.time(10), to: Fixture.time(40), reason: reason))
            let made = Result { () throws(FlowValueRefusal) in
                try FlowEndInsideGap(connection: connection, gap: gap, bytes: .notReported, lastSeen: nil)
            }
            if reason == .notRunning || reason == .subscriberFellBehind {
                #expect(throws: Never.self) { try made.get() }
            } else {
                #expect(throws: FlowValueRefusal.gapCannotEndFlow) { try made.get() }
            }
        }
    }

    func record(
        facts: FlowFacts,
        sessionID: SessionID? = nil,
        attribution: FlowAttribution,
        destination: FlowFact<DestinationKey>? = nil,
        firstContact: FlowFirstContact? = nil,
        revision: Int64 = 1
    ) throws(FlowValueRefusal) -> FlowRecord {
        try FlowRecord(
            revision: revision,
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
