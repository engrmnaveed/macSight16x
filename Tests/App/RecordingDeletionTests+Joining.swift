// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightPresentation
import SightStore
import SightVitals
import Synchronization
import Testing

extension RecordingDeletionTests {
    private func startForKeep(early: Bool) async throws -> Run {
        // The live owner waits for new runs. Also exercise the store's gate if opening reports success early.
        let afterStart = Mutex(false)
        let run = try await Run { parts in
            let open = parts.opening
            parts.opening = { pipeline, limit in
                if early, afterStart.withLock({ $0 }) {
                    return true
                }
                return await open(pipeline, limit)
            }
        }
        try await run.start()
        afterStart.withLock { $0 = true }
        return run
    }

    @Test(arguments: [false, true])
    func `a Keep inquiry joins an admitted erase even before the writer can commit`(early: Bool) async throws {
        let run = try await startForKeep(early: early)
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        try await rig.record(1, by: owner, count: 1)
        let parts = try await UninstallRunTests.Example().make(owner)
        let store = try #require(await owner.started.store)
        let clock = rig.time.clock
        var release: (@Sendable () -> Void)?
        defer { release?() }
        var inquiry: Task<Observed<Bool>, Never>?
        try await rig.whileWriterIsBusy {
            let deletion = Task { await record.erase() }
            try await rig.wait { await owner.deletion != nil }
            release = await rig.holdNextScrub(in: store.flows)
            inquiry = Task {
                let answer = await parts.isEarlierDeletionOwed()
                #expect(await owner.deletion == nil)
                return answer
            }
            try await rig.wait { clock.isWaiting(until: clock.now + .milliseconds(50)) }
            let cancelled = Task { await parts.isEarlierDeletionOwed() }
            cancelled.cancel()
            #expect(await cancelled.value == .known(true))
            let other = try OpenCopy(beside: rig.file)
            defer { withExtendedLifetime(other) {} }
            #expect(await parts.isAnotherCopyOpen())
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
            #expect(!deletion.isCancelled)
        }
        try await rig.wait { !store.flows.givesFarEnds }
        #expect(await store.flows.isClearingOwed())
        if early {
            try await rig.wait { await owner.standing == .recording }
            clock.pass(.seconds(1))
            #expect(await inquiry?.value == .known(true))
        } else {
            #expect(await owner.standing == .opening)
            #expect(clock.isWaiting(until: clock.now + .milliseconds(50)))
        }
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)

        release?()
        try await rig.wait { store.flows.givesFarEnds }
        try await rig.advance { await owner.standing == .recording }
        clock.pass(.seconds(1))
        if !early {
            #expect(await inquiry?.value == .known(false))
        }
        #expect(await !store.flows.isClearingOwed())
        #expect(await parts.isEarlierDeletionOwed() == .known(false))
        _ = await owner.stop(.quit)
    }

    @Test func `deleting the last answer creates its own cleanup debt before a reader releases the log`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner) = (run.rig, run.owner)
        let answers = try #require(await owner.started.store?.answers)
        let program = try #require(ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.reader"))
        try await answers.keep(.agent, for: program)
        let debts = "SELECT count(*) FROM program_answer_debt"
        #expect(try rig.count(debts) == 0)
        try await rig.alongside("BEGIN; SELECT * FROM program_answer") {
            #expect(await run.record.erase() == nil)
            let kept = try rig.count("SELECT count(*) FROM program_answer")
            let owed = try rig.count(debts)
            #expect(kept == 0 && owed == 1)
        }
        await owner.pullEnded()
        #expect(try rig.count(debts) == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `without a pipeline the stop itself joins an admitted deletion before closing`() async throws {
        let run = try await Run()
        let (rig, owner) = (run.rig, run.owner)
        rig.apps.answers.withLock { $0.catalog = false }
        await owner.start()
        try await rig.wait { await owner.firstMinuteEnded }
        #expect(await owner.started.pipeline == nil)
        var deletion: Task<EraseFailure?, Never>?
        var quit: Task<LiveStopped, Never>?
        try await rig.whileWriterIsBusy {
            deletion = Task { await run.record.erase() }
            try await rig.wait { await owner.deletion != nil }
            quit = Task { await owner.stop(.quit) }
            try await rig.wait { await owner.standing == .over }
            await owner.steps?.value
            await owner.jobs?.value
            #expect(await owner.started.store != nil)
        }
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        #expect(await quit?.value == .ended(isRebuildOwed: nil))
        #expect(try rig.count("SELECT count(*) FROM flow_progress WHERE erased_at IS NOT NULL") == 1)
    }

    @Test func `the minute finishes writing before deletion even while the lists are unavailable`() async throws {
        let entered = RecordingWait()
        let finish = RecordingWait()
        defer { entered.release() }
        defer { finish.release() }
        let run = try await Run { parts in
            parts.cleanup = { store in
                await entered.wait()
                await finish.wait()
                let signature = ProgramSignature(storedTeam: "EXAMPLETM1", storedIdentifier: "com.example.reader")
                if let signature {
                    try? await store.answers?.keep(.agent, for: signature)
                }
            }
        }
        let (rig, owner) = (run.rig, run.owner)
        rig.apps.answers.withLock { $0.registry = false }
        await owner.start()
        try await entered.reached()
        let deletion = Task { await run.record.erase() }
        try await rig.wait { await owner.deletion != nil }
        entered.release()
        try await finish.reached()
        await run.record.refresh()
        finish.release()
        #expect(await deletion.value == nil)
        try await rig.wait { await owner.firstMinuteEnded }
        #expect(try rig.count("SELECT count(*) FROM program_answer") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `a discovery made during deletion gets its turn without another minute`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner) = (run.rig, run.owner)
        let question = RecordingWait()
        defer { question.release() }
        rig.apps.answers.withLock {
            $0.named = .app(RecordingApps.app("New"))
            $0.question = question
        }
        let check = Task { await owner.checkDefaultBrowser() }
        try await question.reached()
        var deletion: Task<EraseFailure?, Never>?
        try await rig.whileWriterIsBusy {
            deletion = Task { await run.record.erase() }
            try await rig.wait { await owner.deletion != nil }
            question.release()
            await check.value
            #expect(await owner.changes.isOwed)
        }
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        await owner.latestTurn?.value
        #expect(await !owner.changes.isOwed)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'New'") == 1)
        _ = await owner.stop(.quit)
    }

    @Test func `a deletion while the writer opens retries the replacement runs before the first minute`() async throws {
        let gate = RecordingWait()
        defer { gate.release() }
        let calls = Mutex(0)
        let run = try await Run { parts in
            let open = parts.opening
            parts.opening = { pipeline, limit in
                let first = calls.withLock {
                    $0 += 1
                    return $0 == 1
                }
                if first {
                    await gate.wait()
                    return false
                }
                #expect(limit == LiveWiring<RealParts>.openingLimit)
                return await open(pipeline, limit)
            }
        }
        let start = Task { await run.owner.start() }
        try await gate.reached()
        #expect(await run.record.erase() == nil)
        gate.release()
        try await run.rig.advance { await run.owner.standing != .opening }
        await start.value
        #expect(calls.withLock { $0 } >= 2)
        #expect(await run.owner.standing == .recording)
        #expect(run.rig.last?.days != nil)
        _ = await run.owner.stop(.quit)
    }

    @Test func `a list queued behind the installation joined by deletion gets a new turn`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner) = (run.rig, run.owner)
        var deletion: Task<EraseFailure?, Never>?
        try await rig.whileWriterIsBusy {
            rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("First")) }
            Task { await owner.listsChanged() }
            try await rig.wait { await owner.saving != nil }
            rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("Second")) }
            Task { await owner.listsChanged() }
            try await rig.wait { await owner.changes.known == 2 }
            deletion = Task { await run.record.erase() }
            try await rig.wait { await owner.deletion != nil }
        }
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        await owner.latestTurn?.value
        #expect(await !owner.changes.isOwed)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Second'") == 1)
        _ = await owner.stop(.quit)
    }

    @Test func `cleanup is retried before store time is settled`() async throws {
        let calls = Mutex(0)
        let run = try await Run { parts in
            parts.cleanup = { store in
                calls.withLock { $0 += 1 }
                await store.flows.retryCleanup()
            }
        }
        let gate = RecordingWait()
        defer { gate.release() }
        run.rig.apps.answers.withLock { $0.wait = gate }
        let start = Task { await run.owner.start() }
        try await gate.reached()
        let store = try #require(await run.owner.started.store)
        try #require(run.owner.parts.storeTime(of: store) == nil)
        await run.owner.doJobs()
        #expect(calls.withLock { $0 } == 1)
        let stop = Task { await run.owner.stop(.quit) }
        try await run.rig.wait { await run.owner.standing == .over }
        gate.release()
        await start.value
        _ = await stop.value
    }

    @Test func `after a stop even a database still open for the minute refuses a new act`() async throws {
        let gate = RecordingWait()
        defer { gate.release() }
        let run = try await Run { parts in
            parts.cleanup = { _ in await gate.wait() }
        }
        let (rig, owner) = (run.rig, run.owner)
        rig.apps.answers.withLock { $0.registry = false }
        await owner.start()
        try await gate.reached()
        let quit = Task { await owner.stop(.quit) }
        try await rig.wait { await owner.standing == .over }
        try #require(await owner.started.store != nil)
        #expect(await owner.deleteRecord(using: run.wiring) == .other)
        gate.release()
        _ = await quit.value
        #expect(try rig.count("SELECT count(*) FROM flow_progress WHERE erased_at IS NOT NULL") == 0)
    }
}
