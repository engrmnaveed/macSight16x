// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The codes the tables allow, compared with the codes `SightFlows` gives its values: the two are written in two
/// packages, and a code added to one must be added to the other. `FlowsSchemaCodeTests` holds the tables' own lists
/// against the schema's text.
struct FlowCodeAgreementTests {
    private static func codes(_ values: [some FlowCoded]) -> [Int] {
        values.map { Int($0.code) }.sorted()
    }

    private static let sources = ["flow_run.source", "flow_gap.source", "flow_minute.source", "flow_hour.source"]
    private static let coverages = ["existence", "process", "remote", "host", "bytes", "start_end", "direction"]
        .map { "flow_run.cov_" + $0 }

    /// Every enumeration's codes, by the columns that hold them.
    private static let coded: [([String], [Int])] = [
        (sources, codes([ConnectionProviderID.sampling, .contentFilter, .demo])),
        (coverages, codes(Coverage.allCases)),
        (["flow_run.scope"], codes(ProcessScope.allCases)),
        (["session.rule"], codes(MatchRule.allCases)),
        (["session.kind"], codes(SessionKind.allCases)),
        (["process.validity", "session.root_validity"], codes(SignatureValidity.allCases)),
        (["process.account"], codes(FlowAccount.allCases)),
        (["flow.strength"], codes(AttributionStrength.allCases)),
        (["flow.direction"], codes(Direction.allCases)),
        (["flow_gap.stream"], codes(FlowStream.allCases)),
    ]

    @Test func `each column's CHECK lists the codes its values have`() {
        for (columns, codes) in Self.coded {
            for column in columns {
                #expect(FlowsSchemaCodeTests.codes[column] == codes, "\(column)")
            }
        }
        let kinds = ActorKind.allCases.map { Int($0.code) }.sorted()
        #expect(FlowsSchemaCodeTests.codes["actor.kind"] == kinds)
        let keys = ActorKey.Kind.allCases.map { Int($0.code) }.sorted()
        #expect(FlowsSchemaCodeTests.codes["actor.key_kind"] == keys)
        let reasons = UnknownCode.allCases.map { Int($0.code) }.sorted()
        #expect(FlowsSchemaCodeTests.reason == reasons)
        let tools = [FlowTool.subjectItself, .namedByProcess, .notKnown(.notReported)].map { Int($0.code) }
        #expect(FlowsSchemaCodeTests.codes["flow.tool"] == tools)
    }

    @Test func `the codes in use, of the columns that leave room, are those the values have`() {
        let inUse: [String: [Int]] = [
            "flow.transport": Self.codes(Transport.allCases),
            "flow.host_source": Self.codes(NameSource.allCases),
            "flow_coverage.state": Self.codes(CoverageState.allCases),
            "flow_gap.reason": Self.codes(GapReason.allCases),
        ]
        for (column, codes) in inUse {
            #expect(FlowsSchemaCodeTests.inUse[column] == codes, "\(column)")
        }
    }

    @Test func `the bits in use are those the masks have`() {
        let names = NameSource.allCases.map { Int(NameSourceMask.code(of: [$0])) }.sorted()
        #expect(FlowsSchemaCodeTests.bitsInUse["flow_run.name_sources"] == names)
        let flags: [JoinFlags] = [.provisional, .insideProcessGap, .afterWait, .mayHaveLostSession, .revised]
        #expect(FlowsSchemaCodeTests.bitsInUse["flow.join_flags"] == flags.map { Int($0.code) })
        #expect(flags.reduce(into: JoinFlags()) { $0.formUnion($1) } == .all)
    }

    /// The store's SQL names a few codes itself, where the rule is the statement's own (`StoreSQL+Flows.swift`,
    /// `StoreSQL+FlowWrites.swift`).
    @Test func `the codes written into the store's SQL are the values' own`() {
        #expect(ActorKind.bot.code == 2)
        #expect(ActorKey.Kind.registryAgent.code == 0)
        #expect(JoinFlags.provisional.code == 1)
        #expect(UnknownCode.notCovered.code == 1)
        #expect(UnknownCode.notReported.code == 2)
        #expect(UnknownCode.notKept.code == 3)
        #expect(CoverageState.looking.code == 0)
        #expect(FlowStream.connections.code == 0)
        #expect(DestinationKey.notKept.bytes == [0x04])
    }

    // MARK: - What an UPDATE may name

    /// The columns an UPDATE of `flow` assigns: the names before a single `=` between its SET and its WHERE or FROM.
    private static func assigned(by statement: String) -> Set<String> {
        let body = statement.split(separator: " SET").dropFirst().joined(separator: " SET")
        var depth = 0
        var columns: Set<String> = []
        var word = ""
        for piece in body.split(whereSeparator: \.isWhitespace) {
            if depth == 0, piece == "WHERE" || piece == "FROM" {
                break
            }
            if depth == 0, piece == "=" {
                columns.insert(word)
            }
            // A comparison inside a CASE or a call assigns nothing.
            depth += piece.count { $0 == "(" } - piece.count { $0 == ")" }
            depth += piece.hasSuffix("CASE") ? 1 : 0
            depth -= piece.hasPrefix("END") ? 1 : 0
            word = String(piece)
        }
        return columns
    }

    private static let farEnd: Set = [
        "local_address", "local_port", "local_unknown", "remote_address", "remote_port", "remote_unknown", "host",
        "host_truncated", "host_source", "host_unknown", "destination", "destination_unknown",
    ]
    private static let firstContact: Set = [
        "new_for_actor", "new_for_actor_unknown", "new_for_mac", "new_for_mac_unknown",
    ]

    /// Both ends, the host, the destination and first contact are fixed at a connection's first write. The only
    /// statements that may write them are the browser scrub's, for an actor and for a program, which write them all.
    @Test func `no UPDATE of a connection assigns what its first write fixed, but the browser scrub`() {
        #expect(Self.assigned(by: StoreSQL.flowUpdate) == [
            "bytes_sent", "bytes_received", "bytes_unknown", "last_seen", "end_time", "end_exact", "end_in_gap",
            "sighted", "rev",
        ])
        #expect(Self.assigned(by: StoreSQL.flowEndInsideGap) == [
            "bytes_sent", "bytes_received", "bytes_unknown", "last_seen", "end_time", "end_exact", "end_in_gap", "rev",
        ])
        #expect(Self.assigned(by: StoreSQL.flowRevise) == [
            "actor", "session", "strength", "chain_complete", "root_running", "root_running_unknown", "join_flags",
            "tool", "tool_unknown", "rev",
        ])
        for scrub in [StoreSQL.scrubFlows, StoreSQL.programFlows] {
            #expect(Self.assigned(by: scrub) == Self.farEnd.union(Self.firstContact).union(["rev"]))
        }
    }
}
