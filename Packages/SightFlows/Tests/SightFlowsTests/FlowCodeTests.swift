// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The codes the store keeps: pinned here, because a released code never changes its meaning, read back, and refused
/// when no case has them.
@Suite("Stored codes")
struct FlowCodeTests {
    @Test func `the unknown codes are 1, 2 and 3, and round-trip with a provider's reasons`() throws {
        #expect(UnknownCode.notCovered.code == 1)
        #expect(UnknownCode.notReported.code == 2)
        #expect(UnknownCode.notKept.code == 3)
        for reason in UnknownReason.allCases {
            #expect(UnknownCode(reason).reason == reason)
            #expect(try UnknownCode(code: UnknownCode(reason).code).reason == reason)
        }
        #expect(UnknownCode.notKept.reason == nil, "not kept is Sight's, never a provider's")
        #expect(try UnknownCode(code: 3) == .notKept)
    }

    @Test(arguments: [Int64.min, -1, 0, 4, 15, 255, Int64.max])
    func `a decoder refuses an unknown code it does not know`(_ code: Int64) {
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in try UnknownCode(code: code) })
    }

    @Test func `a fact round-trips with Observed, and not kept has no Observed form`() {
        let facts: [Observed<UInt32>] = [.known(0), .known(7), .unknown(.notCovered), .unknown(.notReported)]
        for observed in facts {
            #expect(FlowFact(observed).observed == observed)
        }
        #expect(FlowFact<UInt32>.unknown(.notKept).observed == nil)
    }

    @Test func `a fact reads from its two columns: a value or a reason, never both or neither`() throws {
        #expect(try FlowFact<Int64>(value: 0, unknownCode: nil) == .known(0))
        #expect(try FlowFact<Int64>(value: nil, unknownCode: 1) == .unknown(.notCovered))
        #expect(try FlowFact<Int64>(value: nil, unknownCode: 3) == .unknown(.notKept))
        #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
            try FlowFact<Int64>(value: 0, unknownCode: 2)
        })
        #expect(Fixture.refuses(.valueAndReasonDisagree) { () throws(FlowValueRefusal) in
            try FlowFact<Int64>(value: nil, unknownCode: nil)
        })
        #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in
            try FlowFact<Int64>(value: nil, unknownCode: 9)
        })
        for fact in [FlowFact<Int64>.known(-3), .unknown(.notCovered), .unknown(.notReported), .unknown(.notKept)] {
            #expect(try FlowFact(value: fact.value, unknownCode: fact.unknownCode?.code) == fact)
        }
    }

    /// Every case's code, as released. Changing one is a change to stored data.
    @Test func `the codes of every enumeration the tables use are pinned`() {
        #expect(ConnectionProviderID.allCases.map(\.code) == [0, 1, 2])
        #expect([ConnectionProviderID.sampling, .contentFilter, .demo].map(\.code) == [0, 1, 2])
        #expect([Transport.tcp, .udp, .other].map(\.code) == [0, 1, 2])
        #expect([Direction.outbound, .inbound].map(\.code) == [0, 1])
        #expect([AttributionStrength.observed, .remembered, .incomplete, .none].map(\.code) == [0, 1, 2, 3])
        #expect(
            [
                GapReason.notRunning, .switchedOff, .fellBehind, .sourceFailed, .subscriberFellBehind, .notLooking,
                .watchLimited, .lookLimited,
            ].map(\.code) == [0, 1, 2, 3, 4, 5, 6, 7]
        )
        #expect([Coverage.exact, .sampled, .inferred, .unavailable].map(\.code) == [0, 1, 2, 3])
        #expect([ProcessScope.sameUser, .allProcesses].map(\.code) == [0, 1])
        #expect([MatchRule.codeSignature, .executablePath].map(\.code) == [0, 1])
        #expect([SessionKind.agent, .bot].map(\.code) == [0, 1])
        #expect(
            [SignatureValidity.notChecked, .invalid, .validWithoutAppleAnchor, .anchoredToApple].map(\.code)
                == [0, 1, 2, 3]
        )
        #expect(
            [ActorKind.app, .agent, .bot, .system, .possibleAgent, .program, .notKnown].map(\.code)
                == [0, 1, 2, 3, 4, 5, 6]
        )
        #expect(
            [ActorKey.Kind.registryAgent, .appBundle, .programPath, .system, .notKnown].map(\.code) == [0, 1, 2, 3, 4]
        )
        #expect([FlowAccount.person, .another].map(\.code) == [0, 1])
        #expect([NameSource.flow, .dnsAnswer, .tlsClientHello].map(\.code) == [0, 1, 2])
        #expect(
            [DestinationClass.unrecognized, .thisMac, .service, .notKept, .notKnown].map(\.code) == [0, 1, 2, 3, 4]
        )
        #expect([FlowStream.connections, .processes].map(\.code) == [0, 1])
        #expect([CoverageState.looking, .overdue, .switchedOff].map(\.code) == [0, 1, 2])
        #expect([PersonsBrowser.Ground.added, .defaultBrowser].map(\.code) == [0, 1])
        #expect(DestinationKey.Kind.allCases.map(\.rawValue) == [0x01, 0x02, 0x03, 0x04])
        #expect(
            [JoinFlags.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession, .revised].map(\.code)
                == [1, 2, 4, 8, 16]
        )
    }

    @Test func `every code reads back, and a code no case has is refused`() throws {
        try roundTrip(ConnectionProviderID.self)
        try roundTrip(Transport.self)
        try roundTrip(PersonsBrowser.Ground.self)
        try roundTrip(Direction.self)
        try roundTrip(AttributionStrength.self)
        try roundTrip(GapReason.self)
        try roundTrip(Coverage.self)
        try roundTrip(ProcessScope.self)
        try roundTrip(MatchRule.self)
        try roundTrip(SessionKind.self)
        try roundTrip(SignatureValidity.self)
        try roundTrip(ActorKind.self)
        try roundTrip(ActorKey.Kind.self)
        try roundTrip(FlowAccount.self)
        try roundTrip(FlowStream.self)
        try roundTrip(CoverageState.self)
        try roundTrip(NameSource.self)
        try roundTrip(DestinationClass.self)
        for code in Int64(8) ... 15 {
            let refused = Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in try GapReason(code: code) }
            #expect(refused, "gap reason \(code) has room in the table and no case yet")
        }
    }

    @Test func `name sources are one mask, and a bit no source has is refused`() throws {
        #expect(NameSourceMask.code(of: []) == 0)
        #expect(NameSourceMask.code(of: Set(NameSource.allCases)) == 7)
        for mask in Int64(0) ... 7 {
            let sources = try NameSourceMask.sources(code: mask)
            #expect(NameSourceMask.code(of: sources) == mask)
        }
        for mask: Int64 in [8, 15, -1] {
            #expect(Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in
                try NameSourceMask.sources(code: mask)
            })
        }
        #expect(NameSourceMask.knownSources(in: 8).isEmpty, "a later source is left out")
        #expect(NameSourceMask.knownSources(in: 8 | 2) == [.dnsAnswer], "and the others stay")
        #expect(NameSourceMask.knownSources(in: 7) == Set(NameSource.allCases))
    }

    func roundTrip<Coded: FlowCoded>(_: Coded.Type) throws {
        let codes = Coded.allCases.map(\.code)
        #expect(Set(codes).count == codes.count, "\(Coded.self) has two cases with one code")
        #expect(codes.allSatisfy { $0 >= 0 })
        for value in Coded.allCases {
            #expect(try Coded(code: value.code) == value)
        }
        for code in [-1, Int64(Coded.allCases.count), 99] {
            let refused = Fixture.refuses(.unknownCode) { () throws(FlowValueRefusal) in try Coded(code: code) }
            #expect(refused, "\(Coded.self) code \(code)")
        }
    }
}
