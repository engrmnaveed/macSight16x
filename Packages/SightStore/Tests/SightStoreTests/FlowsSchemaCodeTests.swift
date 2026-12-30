// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// Every code a CHECK of `flows-1`, `flows-2` or `flows-3` allows, pinned against literal lists: the codes `SightFlows`
/// gives each enumeration (`FlowCoded`, `UnknownCode`, `ActorKind`, `ActorKey.Kind`, `JoinFlags`, `NameSourceMask`,
/// `FlowStream`, `CoverageState`, `FlowTool`, `FlowAccount`, `DestinationKey.Kind`), written out here because a
/// released migration never changes and `SightFlows` may. `FlowCodeAgreementTests` compares these lists with
/// `SightFlows`' own values.
struct FlowsSchemaCodeTests {
    static let flag = [0, 1]
    static let reason = [1, 2, 3]
    static let coverage = [0, 1, 2, 3]
    static let source = [0, 1, 2]

    static let codes: [String: [Int]] = [
        "flow_run.source": source, "flow_run.offset_settled": flag, "flow_run.scope": [0, 1],
        "flow_run.cov_existence": coverage, "flow_run.cov_process": coverage, "flow_run.cov_remote": coverage,
        "flow_run.cov_host": coverage, "flow_run.cov_bytes": coverage, "flow_run.cov_start_end": coverage,
        "flow_run.cov_direction": coverage, "flow_run.can_enforce": flag,
        "actor.kind": [0, 1, 2, 3, 4, 5, 6], "actor.key_kind": [0, 1, 2, 3, 4], "actor.key_truncated": flag,
        "actor.name_truncated": flag,
        "session.rule": [0, 1], "session.kind": [0, 1], "session.chain_complete": flag,
        "session.project_path_truncated": flag, "session.project_none": flag, "session.project_unknown": reason,
        "session.host_none": flag, "session.host_unknown": reason, "session.first_seen_is_start": flag,
        "session.end_exact": flag,
        "session.root_path_truncated": flag, "session.root_path_unknown": reason,
        "session.root_signing_id_truncated": flag, "session.root_team_id_truncated": flag,
        "session.root_platform": flag, "session.root_ad_hoc": flag, "session.root_validity": [0, 1, 2, 3],
        "session.root_signing_unknown": reason, "session.root_signing_none": flag, "process.signing_none": flag,
        "process.path_truncated": flag, "process.path_unknown": reason, "process.name_truncated": flag,
        "process.name_unknown": reason, "process.signing_id_truncated": flag, "process.team_id_truncated": flag,
        "process.platform": flag, "process.ad_hoc": flag, "process.validity": [0, 1, 2, 3],
        "process.signing_unknown": reason, "process.parent_unknown": reason, "process.account": [0, 1],
        "process.account_unknown": reason, "process.exit_exact": flag,
        "flow.process_unknown": reason, "flow.strength": [0, 1, 2, 3], "flow.chain_complete": flag,
        "flow.root_running": flag, "flow.root_running_unknown": reason, "flow.tool": [0, 1, 2],
        "flow.tool_unknown": reason, "flow.local_unknown": reason,
        "flow.remote_unknown": reason, "flow.direction": [0, 1], "flow.direction_unknown": reason,
        "flow.host_truncated": flag, "flow.host_unknown": reason,
        "flow.destination_unknown": [1, 2], "flow.bytes_unknown": reason, "flow.first_seen_is_start": flag,
        "flow.end_exact": flag, "flow.end_in_gap": flag, "flow.new_for_actor": flag,
        "flow.new_for_actor_unknown": reason, "flow.new_for_mac": flag, "flow.new_for_mac_unknown": reason,
        "flow.sighted": flag,
        "flow_gap.source": source, "flow_gap.stream": [0, 1],
        "flow_coverage.unreadable_unknown": reason,
        "flow_coverage.over_limit_unknown": reason, "flow_coverage.processes_over_limit_unknown": reason,
        "flow_minute.source": source,
        "flow_hour.source": source,
    ]

    /// Codes of the large tables that leave room, so a new code needs no table of millions of rows rebuilt: the range
    /// each CHECK accepts, and the codes in use. The rest are reserved: nothing writes them, and no value has them.
    static let ranges: [String: ClosedRange<Int>] = [
        "flow.transport": 0 ... 7, "flow.host_source": 0 ... 7, "flow_hour.class": 0 ... 15,
        "flow_coverage.state": 0 ... 7, "flow_gap.reason": 0 ... 15,
        "flow.local_port": 0 ... 65535, "flow.remote_port": 0 ... 65535,
    ]
    static let inUse: [String: [Int]] = [
        "flow.transport": [0, 1, 2], "flow.host_source": [0, 1, 2], "flow_hour.class": [0, 1, 2, 3, 4],
        "flow_coverage.state": [0, 1, 2], "flow_gap.reason": [0, 1, 2, 3, 4, 5, 6, 7],
    ]

    /// Bit masks: every bit a CHECK accepts, and the bits in use. A run's name sources leave room for the host sources
    /// reserved in `flow.host_source`; the join flags are exact.
    static let masks = ["flow_run.name_sources": 255, "flow.join_flags": 31]
    static let bitsInUse = ["flow_run.name_sources": [1, 2, 4], "flow.join_flags": [1, 2, 4, 8, 16]]

    static func tables() async throws -> [String: String] {
        let fixture = try await FlowsDatabase.make(withGraph: false)
        return try await fixture.pool.read(FlowsDatabase.tableSQL)
    }

    @Test func `every coded column's CHECK lists exactly its codes`() async throws {
        var found: [String: [Int]] = [:]
        for (table, sql) in try await Self.tables() {
            for match in sql.matches(of: #/CHECK \((\w+) IN \(([\d, ]+)\)\)/#) {
                found[table + "." + match.output.1] = match.output.2.split(separator: ",").compactMap {
                    Int($0.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        #expect(found == Self.codes)
    }

    @Test func `the codes with room accept their range, and the codes in use lie inside it`() async throws {
        var found: [String: ClosedRange<Int>] = [:]
        for (table, sql) in try await Self.tables() {
            for match in sql.matches(of: #/CHECK \((\w+) BETWEEN (\d+) AND (\d+)\)/#) {
                if let low = Int(match.output.2), let high = Int(match.output.3) {
                    found[table + "." + match.output.1] = low ... high
                }
            }
        }
        #expect(found == Self.ranges)
        for (column, codes) in Self.inUse {
            #expect(codes.allSatisfy { Self.ranges[column]?.contains($0) == true }, "\(column)")
        }
    }

    @Test func `the bit masks and the destination key's kinds`() async throws {
        let tables = try await Self.tables()
        var masks: [String: Int] = [:]
        for (table, sql) in tables {
            let found = sql.matches(of: #/CHECK \(\((\w+) & (\d+)\) = (\w+)\)/#)
            for match in found where match.output.1 == match.output.3 {
                masks[table + "." + match.output.1] = Int(match.output.2)
            }
        }
        #expect(masks == Self.masks)
        for (column, bits) in Self.bitsInUse {
            #expect(bits.allSatisfy { ($0 & (Self.masks[column] ?? 0)) == $0 }, "\(column)")
        }

        let kinds = (tables["destination"] ?? "").matches(of: #/WHEN x'([0-9A-F]{2})'/#).map { String($0.output.1) }
        #expect(kinds == ["01", "02", "03", "04"])
        let reasons = (tables["actor"] ?? "").matches(of: #/x'([0-9A-F]{2})'/#).map { String($0.output.1) }
        #expect(reasons == ["01", "02"], "a not-known actor's key is its reason's code, never 3")
    }

    /// Which kinds of actor each kind of key may name (`ActorKind.fits`): every pair is tried, and only these hold.
    @Test func `each kind of key names only the kinds of actor that fit it`() async throws {
        let fits: [Int: Set<Int>] = [0: [1, 2], 1: [0, 4], 2: [4, 5], 3: [3], 4: [6]]
        let keys: [Int: Data] = [0: Data("k".utf8), 1: Data("/A.app".utf8), 2: Data("/a".utf8), 3: Data(), 4: Data([1])]
        let fixture = try await FlowsDatabase.make()
        try await fixture.pool.write { connection in
            for keyKind in 0 ... 4 {
                for kind in 0 ... 6 {
                    let row = FlowRows.fresh("actor", FlowRows.columns([
                        "kind": kind, "key_kind": keyKind, "key": keys[keyKind], "name": nil,
                    ]))
                    let refusal = FlowsDatabase.refusal {
                        try FlowRows.tryAlone(in: connection) { try FlowRows.write("actor", row, in: connection) }
                    }
                    let fitting = fits[keyKind]?.contains(kind) == true
                    #expect((refusal == nil) == fitting, "kind \(kind), key kind \(keyKind)")
                    #expect(fitting || refusal?.message == "CHECK constraint failed: kind_fits_key")
                }
            }
        }
    }
}
