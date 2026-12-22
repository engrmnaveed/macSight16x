// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet

/// Stored sessions, runs, gaps and minutes of coverage as `SightFlows`' values, each made by its own checked
/// initializer.
extension FlowRow {
    // MARK: - Sessions

    /// A row of `StoreSQL.sessionByID` or `StoreSQL.sessionsDuring`.
    func sessionRecord() throws -> FlowSessionRecord {
        guard let root = try sessionRoot("root_pid", "root_start", "agent_key", "rule") else {
            throw FlowRowRefusal.missing
        }
        let outerID: UUID? = try optional("outer_uuid")
        let host: String? = try optional("host_name")
        let session = try FlowSession(
            root: root,
            actor: flowActor(),
            outer: sessionRoot("outer_pid", "outer_start", "outer_agent_key", "outer_rule"),
            isChainComplete: value("chain_complete"),
            project: FlowSessionFact(
                value: project(),
                isAbsent: value("project_none"),
                unknownCode: optional("project_unknown")
            ),
            hostName: FlowSessionFact(
                value: host.map { ObservedString($0) },
                isAbsent: value("host_none"),
                unknownCode: optional("host_unknown")
            ),
            firstSeen: time("first_seen"),
            firstSeenIsStart: value("first_seen_is_start"),
            end: sessionEnd()
        )
        return try FlowSessionRecord(
            id: SessionID(rawValue: value("uuid")),
            actorID: ActorID(rawValue: value("actor_uuid")),
            outerID: outerID.map(SessionID.init(rawValue:)),
            session: session
        )
    }

    private func project() throws -> FlowProject? {
        let id: UUID? = try optional("project_uuid")
        let path = try text("project_path", truncated: "project_path_truncated")
        guard id != nil || path != nil else { return nil }
        return try FlowProject(id: id.map(ProjectID.init(rawValue:)), path: path)
    }

    private func sessionEnd() throws -> FlowSessionEnd? {
        guard let lastSeen = try optionalTime("end_last_seen") else { return nil }
        return try FlowSessionEnd(lastSeen: lastSeen, foundGone: time("end_found_gone"), isExact: value("end_exact"))
    }

    // MARK: - Runs, gaps and coverage

    /// A row of `flow_run`.
    func runRecord() throws -> FlowRunRecord {
        let run = try FlowRun(
            source: coded("source"),
            started: time("started"),
            streamOffset: value("stream_offset"),
            offsetSettled: value("offset_settled"),
            scope: coded("scope"),
            coverage: ConnectionCoverage(
                existence: coded("cov_existence"),
                process: coded("cov_process"),
                remoteAddress: coded("cov_remote"),
                hostName: coded("cov_host"),
                bytes: coded("cov_bytes"),
                startAndEnd: coded("cov_start_end"),
                direction: coded("cov_direction")
            ),
            nameSources: NameSourceMask.sources(code: value("name_sources")),
            canEnforce: value("can_enforce")
        )
        return try FlowRunRecord(
            id: FlowRunID(rawValue: value("id")),
            run: run,
            readThrough: time("read_through"),
            latestLook: optionalTime("latest_look"),
            ended: optionalTime("ended")
        )
    }

    /// A row of `flow_gap`.
    func flowGap() throws -> FlowGap {
        guard let gap = try ObservationGap(from: time("start"), to: time("finish"), reason: coded("reason")) else {
            throw FlowRowRefusal.malformed
        }
        return try FlowGap(source: coded("source"), stream: coded("stream"), gap: gap)
    }

    /// A row of `flow_coverage`.
    func coverageReading() throws -> CoverageReading {
        let interval: Int64? = try optional("interval_ms")
        return try CoverageReading(
            run: FlowRunID(rawValue: value("run")),
            minute: value("minute"),
            interval: interval.map { .milliseconds($0) },
            state: coded("state"),
            unreadable: CountReading(
                latest: countFact("unreadable", reason: "unreadable_unknown"),
                maximum: count("unreadable_max")
            ),
            overLimit: CountReading(
                latest: countFact("over_limit", reason: "over_limit_unknown"),
                maximum: count("over_limit_max")
            ),
            processesOverLimit: countFact("processes_over_limit", reason: "processes_over_limit_unknown")
        )
    }
}
