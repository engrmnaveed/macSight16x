// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

/// Every time that crosses between the pipeline and the flow tables, moved by what store time was corrected since the
/// start (store.md §7). A time that is added to one of these values must be moved here too: a test compares what is
/// stored with a corrected clock and with one that was right all along.
extension StoreLife {
    // MARK: - From the pipeline

    /// A run the pipeline has begun, whose offset is settled when store time is.
    func stored(_ run: FlowRun) throws(FlowValueRefusal) -> FlowRun {
        try run.moved(to: stored(run.started), by: moved, isSettled: isSettled)
    }

    /// A batch. `run` gives a run as it is stored.
    func stored(_ batch: FlowBatch, run: (FlowRunID) throws -> FlowRun) throws -> FlowBatch {
        guard moved != 0 else { return batch }
        return try FlowBatch(
            runs: batch.runs.map { try stored($0, of: run($0.run)) },
            sessions: batch.sessions.map { try $0.moved(by: stored) },
            sessionsNotKept: batch.sessionsNotKept,
            changes: batch.changes.map(stored),
            signatures: batch.signatures,
            exits: batch.exits.map { try FlowProcessExit(
                process: $0.process,
                time: stored($0.time),
                isExact: $0.isExact
            ) },
            gaps: batch.gaps.map { try FlowGap(source: $0.source, stream: $0.stream, gap: stored($0.gap)) },
            coverage: batch.coverage.map(stored)
        )
    }

    private func stored(_ progress: FlowRunProgress, of run: FlowRun) throws(FlowValueRefusal) -> FlowRunProgress {
        try FlowRunProgress(
            run: progress.run,
            of: run,
            readThrough: stored(progress.readThrough),
            latestLook: progress.latestLook.map(stored),
            ended: progress.ended.map(stored)
        )
    }

    private func stored(_ change: FlowChange) throws(FlowValueRefusal) -> FlowChange {
        switch change {
        case let .opened(opening):
            try .opened(FlowOpening(
                run: opening.run,
                facts: stored(opening.facts),
                attribution: opening.attribution,
                destination: opening.destination
            ))
        case let .updated(facts):
            try .updated(stored(facts))
        case let .endedInsideGap(end):
            try .endedInsideGap(stored(end))
        case .revised:
            change
        }
    }

    private func stored(_ facts: FlowFacts) throws(FlowValueRefusal) -> FlowFacts {
        let firstSeen = stored(facts.firstSeen)
        let lastSeen = max(stored(facts.lastSeen), firstSeen)
        let end = try facts.end.map { end throws(FlowValueRefusal) in
            try FlowEnd(time: max(stored(end.time), lastSeen), isExact: end.isExact, isInsideGap: end.isInsideGap)
        }
        return try FlowFacts(
            connection: facts.connection,
            source: facts.source,
            process: facts.process,
            transport: facts.transport,
            local: facts.local,
            remote: facts.remote,
            direction: facts.direction,
            hostName: facts.hostName,
            bytes: facts.bytes,
            firstSeen: firstSeen,
            firstSeenIsStart: facts.firstSeenIsStart,
            lastSeen: lastSeen,
            end: end,
            sighted: facts.sighted
        )
    }

    private func stored(_ end: FlowEndInsideGap) throws(FlowValueRefusal) -> FlowEndInsideGap {
        let gap = stored(end.gap)
        return try FlowEndInsideGap(
            connection: end.connection,
            gap: gap,
            bytes: end.bytes,
            lastSeen: end.lastSeen.map { min(stored($0), gap.from) }
        )
    }

    /// A gap that began under an earlier run keeps its beginning, and never ends before it.
    func stored(_ gap: ObservationGap) -> ObservationGap {
        let from = stored(gap.from)
        return ObservationGap(from: from, to: max(stored(gap.to), from), reason: gap.reason) ?? gap
    }

    private func stored(_ reading: CoverageReading) throws(FlowValueRefusal) -> CoverageReading {
        try CoverageReading(
            run: reading.run,
            minute: reading.minute + movedMinutes * 60,
            interval: reading.interval,
            state: reading.state,
            unreadable: reading.unreadable,
            overLimit: reading.overLimit,
            processesOverLimit: reading.processesOverLimit
        )
    }

    // MARK: - To the pipeline

    /// What is stored with no end, in the pipeline's time.
    func given(_ left: FlowLeftovers) throws(FlowValueRefusal) -> FlowLeftovers {
        guard moved != 0 else { return left }
        return try FlowLeftovers(
            runs: left.runs.map { record throws(FlowValueRefusal) in
                try FlowRunRecord(
                    id: record.id,
                    run: record.run.moved(
                        to: given(record.run.started),
                        by: record.run.started.stored >= storedStart ? -moved : 0,
                        isSettled: record.run.offsetSettled
                    ),
                    readThrough: given(record.progress.readThrough),
                    latestLook: record.progress.latestLook.map(given),
                    ended: record.progress.ended.map(given)
                )
            },
            connections: left.connections,
            sessions: left.sessions.map { session throws(FlowValueRefusal) in try session.moved(by: given) },
            losses: left.losses.map { gap throws(FlowValueRefusal) in
                let from = given(gap.from)
                return try FlowGapRecord(
                    source: gap.source, stream: gap.stream, from: from, to: max(from, given(gap.to)), reason: gap.reason
                )
            }
        )
    }
}

private extension FlowRun {
    /// The same run from another moment on, with another difference from its provider's time.
    func moved(
        to started: Date,
        by seconds: Double,
        isSettled: Bool
    ) throws(FlowValueRefusal) -> FlowRun {
        try FlowRun(
            source: source,
            started: started,
            streamOffset: streamOffset + seconds,
            offsetSettled: isSettled,
            scope: scope,
            coverage: coverage,
            nameSources: nameSources,
            canEnforce: canEnforce
        )
    }
}

private extension FlowSession {
    /// The same session with each of its times moved.
    func moved(by move: (Date) -> Date) throws(FlowValueRefusal) -> FlowSession {
        try FlowSession(
            rootProgram: rootProgram,
            actor: actor,
            outer: outer,
            isChainComplete: isChainComplete,
            project: project,
            hostName: hostName,
            firstSeen: move(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            end: end.map { end throws(FlowValueRefusal) in
                let lastSeen = move(end.lastSeen)
                return try FlowSessionEnd(
                    lastSeen: lastSeen,
                    foundGone: max(move(end.foundGone), lastSeen),
                    isExact: end.isExact
                )
            }
        )
    }
}
