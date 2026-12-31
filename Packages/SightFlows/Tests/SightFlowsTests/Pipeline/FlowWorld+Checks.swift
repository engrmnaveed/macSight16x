// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What a made-up world is held to, on the way and at its end.
extension FlowWorld {
    // MARK: - On the way

    /// After every step: no batch held a far end it must not, and no run was said to be read too far.
    mutating func checkSteps() {
        checkBatches()
        checkPromises()
        for run in bench.core.lanes.values.compactMap(\.run?.id) where opened[run] == nil {
            opened[run] = bench.moment.store
        }
    }

    /// No batch may hold the far end of a connection whose question is open, or of a browser's by the list the store
    /// had when it took the batch.
    private mutating func checkBatches() {
        for place in checkedBatches ..< bench.sink.batches.count {
            let isLonger = bench.sink.browsersOfBatches[place] == Self.longerList
            for change in bench.sink.batches[place].changes {
                guard let process = keptFarEnd(of: change) else { continue }
                let isBrowser = isLonger ? process.isBrowserByLongerList : process.isBrowser
                let isSettled = process.settles.map { $0 <= bench.now } == true
                #expect(!isBrowser, "seed \(seed): the far end of \(process.kind) was handed to the store")
                #expect(isSettled, "seed \(seed): \(process.kind) was not settled")
            }
        }
        checkedBatches = bench.sink.batches.count
    }

    /// Whose far end a change would have the store keep, if it would. Of a row that the store has cleared a later
    /// record may still say it, for a few seconds after the list changed, where the pipeline knows only that the
    /// program may be a browser's (`FlowOwner.isBrowsers(by:)`). The store then leaves it out.
    private func keptFarEnd(of change: FlowChange) -> WorldProcess? {
        switch change {
        case let .opened(opening) where !opening.facts.isFarEndNotKept:
            opening.facts.process.value.flatMap { processes[$0] }
        case let .updated(facts) where !facts.isFarEndNotKept && !hasCleared(facts.connection):
            facts.process.value.flatMap { processes[$0] }
        case let .revised(revision) where revision.keepsFarEnd:
            revision.attribution.process.flatMap { processes[$0.key] }
        case .opened, .updated, .revised, .endedInsideGap:
            nil
        }
    }

    /// Whether a far end is gone from the store, or was never there. None ever comes back.
    private func hasCleared(_ connection: ConnectionID) -> Bool {
        bench.sink.rows[connection]?.facts.isFarEndNotKept == true
    }

    /// Whatever the store says a run was read through, it has: if Sight stopped now, the next start's gap would cover
    /// all that is missing. A run read no further than its start says nothing of what was open then.
    private func checkPromises() {
        for (source, ledger) in ledgers {
            guard let run = bench.core.lanes[source]?.run,
                  let read = bench.sink.progress[run.id]?.readThrough, read > run.run.started
            else { continue }
            for (id, entry) in ledger.entries {
                let row = bench.sink.rows[id]
                let first = entry.first.firstSeen.addingTimeInterval(CoreBench.offset)
                // With exact times two may start at one moment, and the later record comes when it was read already.
                if run.run.hasLooks ? first <= read : first < read {
                    #expect(row != nil, "seed \(seed): \(id) is missing from a run read past it")
                }
                if let end = entry.last.end?.time.addingTimeInterval(CoreBench.offset), end < read {
                    #expect(row?.isOpen == false, "seed \(seed): the end of \(id) is missing")
                }
            }
        }
    }

    // MARK: - At its end

    /// Everything the providers' readers were told is in the store as it was told, once, and nothing else is.
    func checkStore(isSettled: Bool) throws {
        #expect(bench.sink.refusals.isEmpty, "seed \(seed)")
        #expect(bench.core.counts.changesRefused == 0, "seed \(seed)")
        #expect(bench.core.counts.recordsRefused == 0, "seed \(seed)")
        #expect(violations + providers.values.map(\.violations.count).reduce(0, +) == 0, "seed \(seed): the world")
        let entries = ledgers.values.reduce(into: [:]) { all, ledger in
            all.merge(ledger.entries) { first, _ in first }
        }
        #expect(Set(bench.sink.rows.keys) == past.union(entries.keys), "seed \(seed)")
        // Quitting before the first opening leaves to the next start what this one would have ended.
        let isOpened = bench.core.lanes.values.allSatisfy { $0.run != nil }
        for id in past where isOpened {
            #expect(bench.sink.rows[id]?.isOpen == false, "seed \(seed): \(id) was left open by a crash")
        }
        var (unexplained, remaining) = (0, 0)
        for (id, entry) in entries {
            let row = try #require(bench.sink.rows[id], "seed \(seed)")
            try check(row, entry)
            unexplained += try checkFarEnd(row, entry)
            remaining += remains(row, isSettled: isSettled) ? 1 : 0
            if isSettled {
                checkActor(row, entry)
            }
        }
        let notKept = bench.core.counts.farEndsNotKept
        #expect(unexplained <= lostToRoom + notKept.roomLimit + notKept.quitting, "seed \(seed)")
        let unsettled = bench.core.counts.farEndsUnsettled
        #expect(unsettled.timeLimit == 0, "seed \(seed): no world lasts that long")
        #expect(
            remaining <= unsettled.roomLimit + (isSettled ? 0 : unsettled.unsigned + unsettled.quitting),
            "seed \(seed): a browser's far end remains and is not counted"
        )
        bench.checkTakenBack(seed)
        checkGaps()
        checkExits()
        if isSettled {
            checkRuns()
            sessions.check(bench.sink.sessions, seed: seed)
        }
    }

    /// An exit is stored only of a process that exited, at the time its record gives.
    private func checkExits() {
        for (process, exit) in bench.sink.exits {
            #expect(processes[process]?.made.exitAt.map { Fixture.time($0) } == exit.time, "seed \(seed)")
        }
    }

    private func check(_ row: SinkModel.Row, _ entry: WorldLedger.Entry) throws {
        let told = try entry.facts()
        #expect(row.facts == (row.facts.isFarEndNotKept ? told.farEndNotKept() : told), "seed \(seed)")
        switch entry.missing {
        case nil:
            #expect(row.end == nil, "seed \(seed)")
        case let .resync(gap):
            #expect(row.end?.gap == Self.stored(gap), "seed \(seed)")
        case .reopened:
            #expect(row.end?.gap.reason == .notRunning, "seed \(seed)")
        }
    }

    /// The far end is kept if no browser could have made the connection, and that could be known in time. Gives one
    /// for a far end not kept with neither to explain it.
    private func checkFarEnd(_ row: SinkModel.Row, _ entry: WorldLedger.Entry) throws -> Int {
        guard let process = row.facts.process.value.flatMap({ processes[$0] }) else {
            #expect(row.facts.isFarEndNotKept, "seed \(seed): nobody knows whose it is")
            return 0
        }
        if process.isBrowser || (process.isBrowserByLongerList && bench.core.browsers == Self.longerList) {
            #expect(row.facts.isFarEndNotKept, "seed \(seed): the far end of \(process.kind) is stored")
            return 0
        }
        guard !process.isInDoubt else {
            #expect(row.facts.isFarEndNotKept, "seed \(seed): \(process.kind) may have been in a browser's session")
            return 0
        }
        guard row.facts.isFarEndNotKept, !(process.isBrowserByLongerList && hasNewBrowsers),
              !(process.kind == .renamed && process.isSignatureRead)
        else { return 0 }
        // A clearing also finds an unread copy if it has a signed one at the same path.
        if process.kind == .renamed, bench.sink.processes.contains(where: { key, stored in
            key != process.made.key && stored.path.value == ObservedString(process.made.path)
                && stored.signing.value == process.made.signing
        }) {
            return 0
        }
        // Nothing is asked before the store has taken the run, and while it is slow what is known now may be forgotten.
        guard process.made.rootForgottenAt == nil || allowed.isEmpty else { return 0 }
        return process.settlesInTime(for: entry.taken) ? 1 : 0
    }

    /// Whether a row has the far end of a renamed copy of a browser though something should have cleared it: once
    /// everything came to rest its signature must have been read, and at a quit it need not have been.
    private func remains(_ row: SinkModel.Row, isSettled: Bool) -> Bool {
        guard let process = row.facts.process.value.flatMap({ processes[$0] }), process.kind == .renamed else {
            return false
        }
        return !row.facts.isFarEndNotKept && (process.isSignatureRead || !isSettled)
    }

    /// A connection that is still open is stored under whom it truly is, once that is known.
    private func checkActor(_ row: SinkModel.Row, _ entry: WorldLedger.Entry) {
        guard entry.isOpen, let process = row.facts.process.value.flatMap({ processes[$0] }),
              let known = process.isFinal, known < bench.now - 10
        else { return }
        #expect(row.attribution.actor.key == ActorKey(of: process.actor), "seed \(seed): \(process.kind)")
        #expect(!row.attribution.joinFlags.contains(.provisional), "seed \(seed)")
        #expect(row.attribution.joinFlags.contains(.mayHaveLostSession) == process.isInDoubt, "seed \(seed)")
    }

    private func checkGaps() {
        for (source, ledger) in ledgers {
            for gap in ledger.gaps.compactMap(Self.stored) where gap.from < gap.to {
                let key = SinkModel.GapKey(source: source, stream: .connections, from: gap.from, reason: gap.reason)
                #expect(bench.sink.gaps[key].map { $0 >= gap.to } == true, "seed \(seed)")
            }
        }
    }

    /// Each run going on was read to the last look, and every whole minute of it has its reading.
    private func checkRuns() {
        for (source, ledger) in ledgers {
            guard let run = bench.core.lanes[source]?.run else {
                Issue.record("seed \(seed): a run was never opened")
                continue
            }
            let progress = bench.sink.progress[run.id]
            #expect(progress?.ended == nil, "seed \(seed)")
            if let look = ledger.look?.addingTimeInterval(CoreBench.offset) {
                #expect(progress?.readThrough == look, "seed \(seed)")
                #expect(progress?.latestLook == look, "seed \(seed)")
            }
            // While the store does not take the run, however long, nothing can be said of its minutes.
            let first = FlowCore.minute(of: opened[run.id] ?? run.run.started) + 60
            for minute in stride(from: first, to: FlowCore.minute(of: bench.moment.store), by: 60) {
                let key = SinkModel.Minute(run: run.id, minute: minute)
                #expect(bench.sink.coverage[key] != nil, "seed \(seed)")
            }
        }
        let ended = bench.sink.progress.values.filter { $0.ended != nil }.count
        #expect(bench.sink.runs.count - ended == ledgers.count, "seed \(seed): a run was left with no end")
    }

    private static func stored(_ gap: ObservationGap) -> ObservationGap? {
        ObservationGap(
            from: gap.from.addingTimeInterval(CoreBench.offset),
            to: gap.to.addingTimeInterval(CoreBench.offset),
            reason: gap.reason
        )
    }
}
