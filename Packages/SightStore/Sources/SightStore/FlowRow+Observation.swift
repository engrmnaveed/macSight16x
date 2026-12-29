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

    /// A row of `StoreSQL.sessionByID` or `StoreSQL.sessionsDuring`. A code this version does not know costs the one
    /// fact that holds it (`UnknownCodes`). Where it is the outer session's, none is known and the chain may be
    /// incomplete.
    func sessionRecord() throws -> SafeReading<FlowSessionRecord> {
        var codes = UnknownCodes()
        guard let program = try sessionProgram(&codes), let actor = try flowActor(of: program.session, &codes) else {
            throw FlowRowRefusal.missing
        }
        let outerID: UUID? = try optional("outer_uuid")
        let outer = try codes.read(
            sessionRoot("outer_pid", "outer_start", "outer_agent_key", "outer_rule"), otherwise: nil
        )
        let isChainComplete = try flag("chain_complete")
        let session = try FlowSession(
            rootProgram: program,
            actor: actor,
            outer: outer,
            isChainComplete: isChainComplete && (outer == nil) == (outerID == nil),
            project: sessionFact(project(), "project", &codes),
            hostName: sessionFact(optional("host_name").map { ObservedString($0) }, "host", &codes),
            firstSeen: time("first_seen"),
            firstSeenIsStart: flag("first_seen_is_start"),
            end: sessionEnd()
        )
        let record = try FlowSessionRecord(
            id: SessionID(rawValue: value("uuid")),
            actorID: ActorID(rawValue: value("actor_uuid")),
            outerID: outer == nil ? nil : outerID.map(SessionID.init(rawValue:)),
            session: session
        )
        return SafeReading(value: record, hasUnknownCode: codes.wereMet)
    }

    /// A fact that has three states, by its value and the columns whose names begin so.
    private func sessionFact<Value>(
        _ value: Value?,
        _ name: String,
        _ codes: inout UnknownCodes
    ) throws -> FlowSessionFact<Value> {
        let isAbsent = try flag(name + "_none")
        return try codes.read(
            FlowSessionFact(value: value, isAbsent: isAbsent, unknownCode: optional(name + "_unknown")),
            otherwise: .unknown(.notReported)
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
        return try FlowSessionEnd(lastSeen: lastSeen, foundGone: time("end_found_gone"), isExact: flag("end_exact"))
    }

    // MARK: - Runs, gaps and coverage

    /// A row of `flow_run`. A source of host names this version does not know is left out of the run's, since the table
    /// leaves room for later ones. Any other code it does not know refuses the row: a run says that Sight was looking,
    /// so one that is left out claims nothing.
    func runRecord() throws -> SafeReading<FlowRunRecord> {
        let nameSources: Int64 = try value("name_sources")
        let known = NameSourceMask.knownSources(in: nameSources)
        guard let source = try storedSource() else { throw FlowValueRefusal.unknownCode }
        let run = try FlowRun(
            source: source,
            started: time("started"),
            streamOffset: value("stream_offset"),
            offsetSettled: flag("offset_settled"),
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
            nameSources: known,
            canEnforce: flag("can_enforce")
        )
        let record = try FlowRunRecord(
            id: FlowRunID(rawValue: value("id")),
            run: run,
            readThrough: time("read_through"),
            latestLook: optionalTime("latest_look"),
            ended: optionalTime("ended")
        )
        return SafeReading(value: record, hasUnknownCode: NameSourceMask.code(of: known) != nameSources)
    }

    /// The provider of a run or a gap, or `nil` for a code that none the store keeps has. Demo mode's is one of them:
    /// the tables accept it and the store never writes it, so a row that holds it is damaged.
    private func storedSource() throws -> ConnectionProviderID? {
        let source: ConnectionProviderID? = try codedIfKnown("source")
        return source == .demo ? nil : source
    }

    /// A row of `flow_gap`. It is read whatever its codes are, since leaving a gap out would say that Sight was
    /// looking. A reason this version does not have reads as not known. A provider or a stream it does not have could
    /// be any, so the gap is given for each.
    func flowGaps() throws -> SafeReading<[FlowGapRecord]> {
        let source = try storedSource()
        let stream: FlowStream? = try codedIfKnown("stream")
        let reason: GapReason? = try codedIfKnown("reason")
        let sources = source.map { [$0] } ?? ConnectionProviderID.allCases.filter { $0 != .demo }
        let streams = stream.map { [$0] } ?? FlowStream.allCases
        let records = try sources.flatMap { source in
            try streams.map { stream in
                try FlowGapRecord(
                    source: source,
                    stream: stream,
                    from: time("start"),
                    to: time("finish"),
                    reason: reason.map { .known($0) } ?? .unknown(.notReported)
                )
            }
        }
        return SafeReading(value: records, hasUnknownCode: source == nil || stream == nil || reason == nil)
    }

    /// A row of `flow_coverage`. A code this version does not know refuses it: a minute says what a provider was doing,
    /// and one with no reading was not observed.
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
