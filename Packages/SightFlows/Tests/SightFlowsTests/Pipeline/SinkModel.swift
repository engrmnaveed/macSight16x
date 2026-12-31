// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet

/// The store as a plain model: it holds what it is given in dictionaries and refuses what the store's rules refuse
/// (store.md §15.4 and §15.7), a whole batch at a time. The real store is held to the same steps in its own package's
/// tests.
struct SinkModel {
    /// Why a batch was refused, for the tests' messages.
    enum Refusal: Error, Hashable {
        case openTwice, unknownRun, outsideCoverage, noOpenRow, farEndWouldChange, notProvisional, otherProcess
        case browserFarEnd, sessionFarEnd, lostSessionFarEnd, bytesReason, endInsideGap, demo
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

    private(set) var runs: [FlowRunID: FlowRun] = [:]
    private(set) var progress: [FlowRunID: FlowRunProgress] = [:]
    private(set) var rows: [ConnectionID: Row] = [:]
    private(set) var sessions: [SessionRoot: FlowSession] = [:]
    /// The program each session was recognized by, as far as the sessions and the connections it was given told of it.
    private var programs: [SessionRoot: FlowRootProgram] = [:]
    private(set) var processes: [ProcessKey: FlowProgram] = [:]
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
    /// How many far ends it left out because its session's row has another program than the connection's answer.
    private(set) var farEndsLeftOut = 0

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
            guard let key = row.attribution.process?.key, let program = processes[key],
                  list.keepsFarEnds(of: program, storedFor: row.attribution.actor.key) else { return false }
            if program.signing.isKnown {
                return true
            }
            return !processes.values.contains {
                $0.signing.isKnown && BrowserRule.isSameText(program.path.value, $0.path.value)
                    && !list.keepsFarEnds(ofProgramAt: $0.path, signing: $0.signing)
            }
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
}

// MARK: - A batch

extension SinkModel {
    private mutating func write(_ batch: FlowBatch) throws(Refusal) {
        for session in batch.sessions {
            sessions[session.root] = session
            learn(session.rootProgram)
        }
        for root in batch.sessionsNotKept {
            sessions[root] = nil
            sessions = sessions.mapValues { (try? $0.leaving(root)) ?? $0 }
        }
        for change in batch.changes {
            try apply(change)
        }
        for signature in batch.signatures {
            learn(signature)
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

    /// A minute's latest reading, with the longest interval and the greatest count of any of its readings.
    private static func merged(_ reading: CoverageReading, onto earlier: CoverageReading?) -> CoverageReading {
        func greatest(_ count: KeyPath<CoverageReading, CountReading>) -> CountReading {
            let most = [reading, earlier].compactMap { $0?[keyPath: count].maximum }.max()
            return (try? CountReading(latest: reading[keyPath: count].latest, maximum: most)) ?? reading[keyPath: count]
        }
        return (try? CoverageReading(
            run: reading.run,
            minute: reading.minute,
            interval: [reading.interval, earlier?.interval].compactMap(\.self).max(),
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

    /// The first program a process ran stands, even across a restart.
    private mutating func learn(_ process: FlowProcess) {
        if let stored = processes[process.key], !process.program.covers(stored) {
            return
        }
        processes[process.key] = process.program
    }

    private mutating func learn(_ signature: FlowSignature) {
        let process = signature.process
        guard processes[process.key] != nil, process.signing.isKnown else { return }
        learn(process)
        guard let stored = processes[process.key], stored.covers(process.program) else {
            if let row = rows[signature.connection], row.attribution.process?.key == process.key,
               row.attribution.session == nil, row.attribution.joinFlags.contains(.provisional),
               !row.facts.isFarEndNotKept
            {
                clear(signature.connection)
                farEndsLeftOut += 1
            }
            return
        }
        if browsers?.keepsFarEnds(ofProgramAt: stored.path, signing: stored.signing) == false {
            for (id, row) in rows where row.attribution.process?.key == process.key && row.attribution.session == nil {
                clear(id)
            }
        }
    }

    /// Notes what is told of the program a session was recognized by. The first program stands: another word is taken
    /// for it only where that has all that is stored, and the same.
    private mutating func learn(_ told: FlowRootProgram) {
        guard let stored = programs[told.session] else {
            programs[told.session] = told
            return
        }
        if Self.has(told, allOf: stored) {
            programs[told.session] = told
        }
    }

    /// Whether one word about a session's program has every fact another has, and the same. Of the registry's agents
    /// the list is asked about nothing but the signature, once there is one.
    private static func has(_ one: FlowRootProgram, allOf other: FlowRootProgram) -> Bool {
        let isSigned = !other.signing.isKnown || one.signing == other.signing
        let isTold = other.session.agent.rawValue.hasPrefix(AgentKey.toldPrefix)
        let needsPath = other.path.isKnown && (isTold || !other.signing.isKnown)
        return isSigned && (!needsPath || one.path == other.path)
    }

    /// Whether a far end is stored. A listed browser's is refused, and so is one of a session unless that is known to
    /// be no browser's. A session goes by what is stored of its program, which may be more than the connection says.
    /// Where the connection names a program that is not the stored one, it is left out and nothing is refused. So it is
    /// where what is stored says a browser and the connection's own word, which knows less, rightly does not.
    ///
    /// One whose answer names no session and may have lost one is refused: that session may have been a browser's.
    ///
    /// Outside a session it asks the whole rule that the pipeline asked. The store refuses what a listed place covers
    /// or may, and looks for the rest in what it has (store.md §15.8). The pipeline is to hand over none of either.
    private func keepsFarEnd(by attribution: FlowAttribution) throws(Refusal) -> Bool {
        guard let browsers else { throw .browserFarEnd }
        guard !attribution.joinFlags.contains(.mayHaveLostSession) else { throw .lostSessionFarEnd }
        guard let told = attribution.rootProgram else {
            guard !browsers.clearsFarEnd(of: attribution) else { throw .browserFarEnd }
            guard let process = attribution.process, let stored = processes[process.key] else { return false }
            return stored.covers(process.program) && browsers.keepsFarEnds(of: stored, storedFor: attribution.actor.key)
        }
        guard let stored = programs[told.session], Self.has(stored, allOf: told) else { return false }
        guard browsers.standing(of: told).keepsFarEnds || browsers.standing(of: stored).keepsFarEnds else {
            throw .sessionFarEnd
        }
        return browsers.standing(of: stored).keepsFarEnds
    }

    private mutating func open(_ opening: FlowOpening) throws(Refusal) {
        var facts = opening.facts
        guard rows[facts.connection] == nil else { throw .openTwice }
        try check(facts, opening.run)
        opening.attribution.rootProgram.map { learn($0) }
        opening.attribution.process.map { learn($0) }
        if !facts.isFarEndNotKept, try !keepsFarEnd(by: opening.attribution) {
            facts = facts.farEndNotKept()
            farEndsLeftOut += 1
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
        revision.attribution.process.map { learn($0) }
        var isKept = revision.keepsFarEnd
        if isKept, try !keepsFarEnd(by: revision.attribution) {
            isKept = false
            farEndsLeftOut += row.facts.isFarEndNotKept ? 0 : 1
        }
        rows[revision.connection]?.attribution = revision.attribution
        if !isKept {
            rows[revision.connection]?.facts = row.facts.farEndNotKept()
        }
    }
}

/// What it keeps gaps and minutes by.
extension SinkModel {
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
}
