// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows

/// The store as the pipeline calls it: the plain model, and gates the test opens by hand.
actor RigSink: FlowSink {
    nonisolated let hold: FlowHold? = nil
    nonisolated let givesFarEnds = true

    private(set) var model = SinkModel()
    private(set) var compactions = 0
    /// How many calls are inside it now, and the most there ever were.
    private(set) var inside = 0
    private(set) var mostInside = 0
    /// What it was told of a quit: whether its files are still to be rebuilt. `nil` until it is told.
    private(set) var toldOfQuit: Bool?
    /// Whether its files still hold something that was cleared.
    private(set) var compaction = FlowCompaction.notOwed
    private var isHeld = false
    private var isHeldUntilQuit = false
    private var isHeldFromRun = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Whether a call is held now.
    var isHolding: Bool {
        !waiting.isEmpty
    }

    /// While held, a call does not come back, or not before a quit is announced.
    func hold(untilQuit: Bool = false) {
        isHeld = true
        isHeldUntilQuit = untilQuit
    }

    /// A run is not opened until `release()`.
    func holdOpeningRuns() {
        isHeldFromRun = true
    }

    func release() {
        isHeld = false
        isHeldFromRun = false
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0.resume() }
    }

    /// Answers the next steps with these; `nil` lets one through.
    func fail(_ failures: [FlowSinkError?]) {
        model.failures = failures
    }

    func erase() {
        model.erase()
    }

    /// Holds what an earlier start of Sight left in another one.
    func begin(after last: SinkModel) {
        model = last
    }

    private func take(_ step: FlowStep) async throws(FlowSinkError) -> FlowStepResult {
        try await answer { $0.take(step) }
    }

    @discardableResult
    private func answer(_ work: (inout SinkModel) -> FlowStepResult) async throws(FlowSinkError) -> FlowStepResult {
        inside += 1
        mostInside = max(mostInside, inside)
        defer { inside -= 1 }
        if isHeld {
            await withCheckedContinuation { waiting.append($0) }
        }
        // As the database does: a write whose task is cancelled stores nothing.
        guard !Task.isCancelled else { throw .writeFailed }
        let result = work(&model)
        if case let .failed(error) = result {
            throw error
        }
        return result
    }

    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers {
        guard case let .leftovers(found) = try await take(.readLeftovers) else { return .none }
        return found
    }

    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        isHeld = isHeld || isHeldFromRun
        guard case let .opened(id) = try await take(.openRun(run.source, run)) else { throw .writeFailed }
        return id
    }

    func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        _ = try await take(.write(batch))
    }

    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        try await answer { $0.scrub(browsers) }
        return FlowScrubResult(connections: 0, compaction: .notOwed)
    }

    /// Its files hold something that was cleared from now on, until they are rebuilt.
    func oweCompaction() {
        compaction = .owed
    }

    /// What a write under way waits for ends, as a store gives up what may wait for another day.
    func prepareToQuit(rebuilding: Bool) {
        toldOfQuit = rebuilding
        if isHeldUntilQuit {
            release()
        }
    }

    func compactIfOwed() async -> FlowCompaction {
        compactions += 1
        guard compaction == .owed else { return .notOwed }
        compaction = .notOwed
        return .done
    }
}
