// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightSampling
import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingStopTests {
    @Test(arguments: [true, false])
    func `a batch in the writer at quit is drained once and the next start has one gap`(late: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let store = try #require(await owner.started.store)
        var first: Task<LiveStopped, Never>?
        try await rig.whileWriterIsBusy {
            try await rig.look(2, by: owner)
            // The pipeline schedules its first question after taking the event. Glance sets a limit only
            // when there is a writer to wait for. Hold that write through the stop.
            let clock = rig.time.clock
            try await rig.wait { clock.isWaiting(until: clock.now + .milliseconds(400)) }
            clock.pass(.milliseconds(400))
            let flush = Task { await owner.glanceOpens() }
            try await rig.wait { clock.isWaiting(until: clock.now + LiveWiring<RealParts>.glanceLimit) }
            // The write cannot have reached the file.
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
            let quit = Task { await owner.stop(.quit) }
            try await rig.wait { await owner.standing == .over }
            first = quit
            if late {
                rig.time.clock.pass(.seconds(2))
                #expect(await quit.value == .outOfTime)
            }
            #expect(!store.flows.database.isClosed)
            flush.cancel()
            await flush.value
        }
        // This is a new question. The first caller got no permission to remove anything.
        #expect(await owner.stop(.quit) == .ended(isRebuildOwed: false))
        #expect(await owner.stop(.uninstallDeletingRecord) == .outOfTime)
        #expect(store.flows.database.isClosed)
        #expect(try rig.count("SELECT count(*) FROM flow") == 2)
        #expect(try rig.count("SELECT count(*) FROM flow_gap WHERE stream = 0 AND reason = 0") == 0)
        if late {
            #expect(try !OpenCopy(beside: rig.file).mayRecord)
            return
        }
        #expect(await first?.value == .ended(isRebuildOwed: false))
        rig.time.clock.pass(.seconds(90))
        let again = try await rig.running()
        await again.glanceOpens()
        #expect(try rig.count("SELECT count(*) FROM flow_run") == 2)
        #expect(try rig.count("""
        SELECT count(*) FROM flow_gap WHERE stream = 0 AND reason = 0
            AND start = (SELECT read_through FROM flow_run ORDER BY id LIMIT 1)
            AND finish = (SELECT started FROM flow_run ORDER BY id DESC LIMIT 1)
        """) == 1)
        #expect(try rig.count("SELECT count(*) FROM flow_gap WHERE stream = 0 AND reason = 0") == 1)
        _ = await again.stop(.quit)
    }

    @Test func `a failed write and the recovery reach the pages without waiting for a minute`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        // An ordinary SQLite error is retryable. A constraint refusal would give up the batch.
        try rig.execute("""
        CREATE TRIGGER hold_batch BEFORE INSERT ON flow BEGIN
            SELECT * FROM missing_table;
        END
        """)
        try await rig.look(1, by: owner)
        await owner.glanceOpens()
        try await rig.advance {
            if (rig.last?.consecutiveFailures ?? 0) > 0 {
                return true
            }
            await owner.glanceOpens()
            return false
        }
        #expect(try rig.places() == .none)
        #expect(rig.last?.hold == nil)
        try rig.execute("DROP TRIGGER hold_batch")
        try await rig.look(1, by: owner, after: 90)
        try await rig.advance { rig.last?.recoveries == 1 }
        #expect(rig.last?.consecutiveFailures == 0)
        #expect(try rig.places().flows == 1)
        _ = await owner.stop(.quit)
    }

    @Test(arguments: [false, true])
    func `a stop during a change invalidates the turn even if the clearing succeeds late`(
        cancel: Bool
    ) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let store = try #require(await owner.started.store)
        let paused = RecordingWait()
        defer { paused.release() }
        rig.apps.answers.withLock { $0.wait = paused }
        let change = Task { await owner.addBrowser(RecordingApps.app()) }
        try await paused.reached()
        try await rig.whileWriterIsBusy {
            paused.release()
            try await rig.wait { store.state.withLock { $0.days != nil } }
            #expect(!store.flows.givesFarEnds)
            #expect(try rig.places().flows == 1)
            let stop = Task { await owner.stop(.uninstallKeepingRecord) }
            try await rig.wait { await owner.standing == .over }
            if cancel {
                stop.cancel()
            } else {
                rig.time.clock.pass(.seconds(10))
            }
            #expect(await stop.value == .outOfTime)
            #expect(!store.flows.database.isClosed)
        }
        _ = await owner.stop(.quit)
        #expect(await change.value == .saved)
        #expect(await owner.stop(.uninstallDeletingRecord) == .outOfTime)
        #expect(store.flows.database.isClosed)
        #expect(try rig.places() == .none)
        #expect(try !OpenCopy(beside: rig.file).mayRecord)
        await owner.start()
        #expect(await owner.standing == .over)
        #expect(rig.reads.starts.withLock { $0 } == 1)
    }

    @Test func `two stops share one failed close and the place stays taken`() async throws {
        let rig = try RecordingRig()
        let closes = Mutex(0)
        let owner = rig.make { parts in
            parts.close = { _ in
                closes.withLock { $0 += 1 }
                return false
            }
        }
        let start = Task { await owner.start() }
        try await rig.finishOpening(owner)
        await start.value
        let database = try #require(await owner.started.store?.flows.database)
        let quit = Task { await owner.stop(.quit) }
        let removal = Task { await owner.stop(.uninstallDeletingRecord) }
        #expect(await quit.value == .databaseStaysOpen)
        #expect(await removal.value == .databaseStaysOpen)
        #expect(closes.withLock { $0 } == 1)
        #expect(!database.isClosed)
        #expect(try !OpenCopy(beside: rig.file).mayRecord)
        #expect(database.close())
    }
}
