// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
@testable import SightStore

/// The real store, whose writes do not come back while the test holds them, as on a disk that hangs.
actor HeldStore: FlowSink {
    private let store: FlowStore
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ store: FlowStore) {
        self.store = store
    }

    nonisolated var hold: FlowHold? {
        store.hold
    }

    nonisolated var givesFarEnds: Bool {
        store.givesFarEnds
    }

    nonisolated func resume(_ clearance: FlowClearance) -> Bool {
        store.resume(clearance)
    }

    func submit(_ batch: FlowBatch) async throws(FlowSinkError) -> Bool {
        try await write(batch)
        return true
    }

    func writeSignaturesAtStop(_ signatures: [FlowSignature]) async throws(FlowSinkError) {
        try await store.writeSignaturesAtStop(signatures)
    }

    func writeLosses(_ gaps: [FlowGap]) async throws(FlowSinkError) {
        try await store.writeLosses(gaps)
    }

    /// Whether a write is held now.
    var isWriting: Bool {
        !waiting.isEmpty
    }

    /// The next write is held, and every other until `release()`.
    func holdBatch() {
        isHeld = true
    }

    func release() {
        isHeld = false
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0.resume() }
    }

    func write(_ batch: FlowBatch) async throws(FlowSinkError) {
        if isHeld {
            await withCheckedContinuation { waiting.append($0) }
        }
        try await store.write(batch)
    }

    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers {
        try await store.leftOpen()
    }

    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID {
        try await store.openRun(run)
    }

    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult {
        try await store.scrubFarEnds(of: browsers)
    }

    var compaction: FlowCompaction {
        get async {
            await store.compaction
        }
    }

    func prepareToQuit(rebuilding: Bool) async {
        await store.prepareToQuit(rebuilding: rebuilding)
    }

    func compactIfOwed() async -> FlowCompaction {
        await store.compactIfOwed()
    }
}
