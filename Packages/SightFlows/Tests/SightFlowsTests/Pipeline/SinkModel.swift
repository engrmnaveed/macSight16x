// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet

/// The store as a plain model: it holds what it is given in dictionaries and refuses what the store's rules refuse
/// (store.md §15.4 and §15.7), a whole batch at a time. The real store is held to the same steps in its own package's
/// tests. One rule the store does not have yet, and is to get before anything live writes to it: no far end in a
/// session that is not known to be no browser's.
struct SinkModel {
    /// Why a batch was refused, for the tests' messages.
    enum Refusal: Error, Hashable {
        case openTwice, unknownRun, outsideCoverage, noOpenRow, farEndWouldChange, notProvisional, otherProcess
        case browserFarEnd, sessionFarEnd, bytesReason, endInsideGap, demo
    }

    /// One stored connection.
    struct Row: Hashable {
        let run: FlowRunID
        var facts: FlowFacts
        var attribution: FlowAttribution
        var end: FlowEndInsideGap?

        var isOpen: Bool {
            facts.end == nil && end == nil
        }
    }

    struct GapKey: Hashable {
        let source: ConnectionProviderID
        let stream: FlowStream
        let from: Date
        let reason: GapReason
    }

    struct Minute: Hashable {
        let run: FlowRunID
        let minute: Int64
    }

    private(set) var runs: [FlowRunID: FlowRun] = [:]
    private(set) var progress: [FlowRunID: FlowRunProgress] = [:]
    private(set) var rows: [ConnectionID: Row] = [:]
    private(set) var sessions: [SessionRoot: FlowSession] = [:]
    /// The program each session was recognized by, as far as the sessions and the connections it was given told of it.
    private var programs: [SessionRoot: FlowRootProgram] = [:]
    private(set) var exits: [ProcessKey: FlowProcessExit] = [:]
    private(set) var gaps: [GapKey: Date] = [:]
    private(set) var coverage: [Minute: CoverageReading] = [:]
    /// The browsers it was last told; `nil` until it is, and until then it takes nothing.
    private(set) var browsers: BrowserList?

    /// Every batch it took, in order.
    private(set) var batches: [FlowBatch] = []
    /// The browsers it had been told when it took each of them.
    private(set) var browsersOfBatches: [BrowserList?] = []
    /// Every step it was asked for, by name.
    private(set) var steps: [String] = []
    /// What was refused by its own rules.
    private(set) var refusals: [Refusal] = []

    /// Errors to answer the next steps with, the first first; `nil` lets a step through.
    var failures: [FlowSinkError?] = []

    /// Takes one step.
    mutating func take(_ step: FlowStep) -> FlowStepResult {
        if case let .scrub(list) = step {
            return scrub(list)
        }
        if let failure = begin(step) {
            return .failed(failure)
        }
        switch step {
        case .scrub:
            return .done
        case .readLeftovers:
            return .leftovers(leftovers)
        case let .openRun(_, run):
            let id = FlowRunID(rawValue: Int64(runs.count + 1))
            runs[id] = run
            progress[id] = try? FlowRunProgress(
                run: id, of: run, readThrough: run.started, latestLook: nil, ended: nil
            )
            return .opened(id)
        case let .write(batch):
            var next = self
            do {
                try next.write(batch)
            } catch {
                refusals.append(error)
                return .failed(.refused)
            }
            self = next
            batches.append(batch)
            browsersOfBatches.append(browsers)
            return .done
        }
    }

    /// Clears what it has of some browsers, by the actor or by the program of each connection. The list stands though
    /// the clearing fails.
    mutating func scrub(_ list: BrowserList) -> FlowStepResult {
        steps.append("scrub")
        browsers = list
        if let failure = nextFailure() {
            return .failed(failure)
        }
        for (id, row) in rows where !mayKeepFarEnd(row, by: list) {
            clear(id)
        }
        return .done
    }

    /// Whether a list leaves a stored connection its far end. One of a session goes by what is stored of that session's
    /// program, as it did when it was written, and not by what its own answer knew.
    private func mayKeepFarEnd(_ row: Row, by list: BrowserList) -> Bool {
        guard let session = row.attribution.session else {
            return BrowserRule.decision(for: BrowserEvidence(row.attribution), in: list).isKept
        }
        return programs[session].map { list.standing(of: $0).keepsFarEnds } ?? false
    }

    /// Clears one connection, as the store may do by itself, without the pipeline's asking.
    mutating func clear(_ id: ConnectionID) {
        guard let row = rows[id] else { return }
        rows[id]?.facts = row.facts.farEndNotKept()
    }

    /// Notes a step other than a scrub, and says why it is not taken, if it is not.
    private mutating func begin(_ step: FlowStep) -> FlowSinkError? {
        var isWrite = true
        switch step {
        case .scrub: break
        case .readLeftovers:
            steps.append("readLeftovers")
            isWrite = false
        case .openRun: steps.append("openRun")
        case .write: steps.append("write")
        }
        return nextFailure() ?? (isWrite && browsers == nil ? .browsersNotNamed : nil)
    }

    private mutating func nextFailure() -> FlowSinkError? {
        failures.isEmpty ? nil : failures.removeFirst()
    }

    /// Forgets everything stored, as an erase does. The list of browsers stands.
    mutating func erase() {
        let (steps, browsers) = (steps, browsers)
        self = SinkModel()
        self.steps = steps
        self.browsers = browsers
    }

    private var leftovers: FlowLeftovers {
        let records = runs.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { id -> FlowRunRecord? in
            guard let run = runs[id], let progress = progress[id], progress.ended == nil else { return nil }
            return try? FlowRunRecord(
                id: id, run: run, readThrough: progress.readThrough, latestLook: progress.latestLook, ended: nil
            )
        }
        return FlowLeftovers(
            runs: records,
            connections: rows.filter(\.value.isOpen).map { .init(id: $0.key, run: $0.value.run) }
                .sorted { $0.id.rawValue < $1.id.rawValue },
            sessions: sessions.values.filter { $0.end == nil }
        )
    }

    // MARK: - A batch

    private mutating func write(_ batch: FlowBatch) throws(Refusal) {
        for session in batch.sessions {
            sessions[session.root] = session
            learn(session.rootProgram)
        }
        for change in batch.changes {
            try apply(change)
        }
        for exit in batch.exits where rows.values.contains(where: { $0.attribution.process?.key == exit.process }) {
            exits[exit.process] = exit
        }
        for gap in batch.gaps {
            let key = GapKey(source: gap.source, stream: gap.stream, from: gap.gap.from, reason: gap.gap.reason)
            gaps[key] = max(gaps[key] ?? gap.gap.to, gap.gap.to)
        }
        for reading in batch.coverage {
            guard runs[reading.run] != nil else { throw .unknownRun }
            let key = Minute(run: reading.run, minute: reading.minute)
            coverage[key] = Self.merged(reading, onto: coverage[key])
        }
        for run in batch.runs {
            guard runs[run.run] != nil else { throw .unknownRun }
            progress[run.run] = run
        }
    }

    private mutating func apply(_ change: FlowChange) throws(Refusal) {
        switch change {
        case let .opened(opening): try open(opening)
        case let .updated(facts): try update(facts)
        case let .endedInsideGap(end): try endInsideGap(end)
        case let .revised(revision): try revise(revision)
        }
    }

    /// A minute's latest reading, with the greatest count of any of its readings.
    private static func merged(_ reading: CoverageReading, onto earlier: CoverageReading?) -> CoverageReading {
        func greatest(_ count: KeyPath<CoverageReading, CountReading>) -> CountReading {
            let most = [reading, earlier].compactMap { $0?[keyPath: count].maximum }.max()
            return (try? CountReading(latest: reading[keyPath: count].latest, maximum: most)) ?? reading[keyPath: count]
        }
        return (try? CoverageReading(
            run: reading.run,
            minute: reading.minute,
            interval: reading.interval,
            state: reading.state,
            unreadable: greatest(\.unreadable),
            overLimit: greatest(\.overLimit),
            processesOverLimit: reading.processesOverLimit
        )) ?? reading
    }

    private func check(_ facts: FlowFacts, _ run: FlowRunID) throws(Refusal) {
        guard let run = runs[run] else { throw .unknownRun }
        guard run.allows(facts) else { throw .outsideCoverage }
        guard facts.end?.isInsideGap != true else { throw .endInsideGap }
    }

    /// Notes what is told of the program a session was recognized by. What is known of it stays, whatever knows less.
    private mutating func learn(_ program: FlowRootProgram) {
        programs[program.session] = programs[program.session]?.completed(by: program) ?? program
    }

    /// Refuses a far end that may not be stored: a listed browser's, and one of a session unless that is known to be
    /// no browser's. A session goes by what is stored of its program, which may be more than the connection says.
    private func checkFarEnd(by attribution: FlowAttribution) throws(Refusal) {
        guard let browsers, !browsers.holds(attribution.actor.key) else { throw .browserFarEnd }
        guard let session = attribution.session else { return }
        guard let program = programs[session], browsers.standing(of: program).keepsFarEnds else { throw .sessionFarEnd }
    }

    private mutating func open(_ opening: FlowOpening) throws(Refusal) {
        let facts = opening.facts
        guard rows[facts.connection] == nil else { throw .openTwice }
        try check(facts, opening.run)
        opening.attribution.rootProgram.map { learn($0) }
        if !facts.isFarEndNotKept {
            try checkFarEnd(by: opening.attribution)
        }
        rows[facts.connection] = Row(run: opening.run, facts: facts, attribution: opening.attribution, end: nil)
    }

    private mutating func update(_ facts: FlowFacts) throws(Refusal) {
        guard let row = rows[facts.connection], row.isOpen else { throw .noOpenRow }
        try check(facts, row.run)
        // One it cleared since stays cleared, whatever the record says.
        guard !row.facts.isFarEndNotKept else {
            rows[facts.connection]?.facts = facts.farEndNotKept()
            return
        }
        guard facts.farEnd == row.facts.farEnd else { throw .farEndWouldChange }
        rows[facts.connection]?.facts = facts
    }

    private mutating func endInsideGap(_ end: FlowEndInsideGap) throws(Refusal) {
        guard let row = rows[end.connection], row.isOpen else { throw .noOpenRow }
        guard runs[row.run]?.bytesReasonInsideGap == end.bytes else { throw .bytesReason }
        rows[end.connection]?.end = end
    }

    private mutating func revise(_ revision: FlowRevision) throws(Refusal) {
        guard let row = rows[revision.connection] else { throw .noOpenRow }
        let isProvisional = row.attribution.joinFlags.contains(.provisional)
        // One that is over is revised only to take its far end back.
        guard row.isOpen || (isProvisional && !revision.keepsFarEnd) else { throw .noOpenRow }
        guard isProvisional else { throw .notProvisional }
        guard row.attribution.process?.key == revision.attribution.process?.key else { throw .otherProcess }
        revision.attribution.rootProgram.map { learn($0) }
        if revision.keepsFarEnd {
            try checkFarEnd(by: revision.attribution)
        }
        rows[revision.connection]?.attribution = revision.attribution
        if !revision.keepsFarEnd {
            rows[revision.connection]?.facts = row.facts.farEndNotKept()
        }
    }
}
