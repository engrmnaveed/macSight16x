// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import Synchronization

/// A store that notes what the pipeline asks of it, for the text of a test that fails: which step is under way, and
/// how many have failed. It can be read while the store or the pipeline hangs.
final class WatchedStore: FlowSink {
    private struct Steps {
        var underWay: [String] = []
        var done: [String] = []
        var failed: [String] = []
    }

    private let store: any FlowSink
    private let steps = Mutex(Steps())
    let expectFailures = Mutex(false)

    init(_ store: any FlowSink) {
        self.store = store
    }

    var hold: FlowHold? {
        store.hold
    }

    var givesFarEnds: Bool {
        store.givesFarEnds
    }

    func resume(_ clearance: FlowClearance) -> Bool {
        store.resume(clearance)
    }

    func submit(_ batch: FlowBatch) async throws(FlowSinkError) -> Bool {
        if expectFailures.withLock({ $0 }) {
            return try await store.submit(batch)
        }
        return try await note("write a batch") { () async throws(FlowSinkError) in try await store.submit(batch) }
    }

    func writeSignaturesAtStop(_ signatures: [FlowSignature]) async throws(FlowSinkError) {
        try await store.writeSignaturesAtStop(signatures)
    }

    func writeLosses(_ gaps: [FlowGap]) async throws(FlowSinkError) {
        try await store.writeLosses(gaps)
    }

    /// Whether a step has failed.
    var hasFailed: Bool {
        steps.withLock { !$0.failed.isEmpty }
    }

    /// What the store was asked so far.
    var said: String {
        let steps = steps.withLock(\.self)
        let underWay = steps.underWay.isEmpty ? "none" : steps.underWay.joined(separator: ", ")
        let failed = steps.failed.isEmpty ? "" : " (\(steps.failed.joined(separator: ", ")))"
        let last = steps.done.last.map { ", the last of them: \($0)" } ?? ""
        return "Step under way: \(underWay). Steps failed: \(steps.failed.count)\(failed). "
            + "Steps done: \(steps.done.count)\(last)."
    }

    private func note<Value, Failure: Error>(
        _ step: String,
        _ work: () async throws(Failure) -> Value
    ) async throws(Failure) -> Value {
        steps.withLock { $0.underWay.append(step) }
        do {
            let value = try await work()
            end(step) { $0.done.append(step) }
            return value
        } catch {
            end(step) { $0.failed.append("\(step): \(error)") }
            throw error
        }
    }

    private func end(_ step: String, _ change: (inout Steps) -> Void) {
        steps.withLock { steps in
            if let index = steps.underWay.firstIndex(of: step) {
                steps.underWay.remove(at: index)
            }
            change(&steps)
        }
    }

    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers {
        try await note("read what was left open") { () async throws(FlowSinkError) in try await store.leftOpen() }
    }

    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        try await note("open a run") { () async throws(FlowSinkError) in try await store.openRun(run) }
    }

    func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        try await note("write a batch") { () async throws(FlowSinkError) in try await store.write(batch) }
    }

    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        try await note("scrub") { () async throws(FlowSinkError) in try await store.scrubFarEnds(of: browsers) }
    }

    var compaction: FlowCompaction {
        get async {
            await store.compaction
        }
    }

    func prepareToQuit(rebuilding: Bool) async {
        await note("prepare to quit") { await store.prepareToQuit(rebuilding: rebuilding) }
    }

    func compactIfOwed() async -> FlowCompaction {
        await note("compact if owed") { await store.compactIfOwed() }
    }
}
