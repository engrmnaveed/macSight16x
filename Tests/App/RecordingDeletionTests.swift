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

@Suite(.timeLimit(.minutes(5)))
struct RecordingDeletionTests {
    struct Run {
        let rig: RecordingRig
        let owner: LiveWiring<RealParts>
        let record: LiveRecord
        let wiring: VitalsWiring

        @MainActor init(
            sources: [any MetricSource] = [],
            _ configure: @Sendable (inout RealParts) -> Void = { _ in }
        ) throws {
            rig = try RecordingRig()
            wiring = VitalsWiring(
                demo: nil, makeLiveSources: { sources }, makeLiveProcesses: { nil }, storeSession: { _, _ in }
            )
            owner = rig.make(provider: wiring.provider, history: wiring.history, configure)
            record = LiveRecord(owner, wiring: wiring)
        }

        func start() async throws {
            let start = Task { await owner.start() }
            try await rig.finishStarting(owner, start)
            await record.refresh()
            #expect(await record.standing == .open(deleted: nil, leftovers: nil))
        }
    }

    private final class CPU: MetricSource {
        let id = CPUFacts.source
        let usage = Mutex(0.25)
        let stopped = RecordingWait()

        func capabilities() async -> SourceCapabilities {
            SourceCapabilities(coverage: [CPUMetric.usage: .sampled])
        }

        func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
            [MetricID(CPUMetric.usage): .known(usage.withLock(\.self))]
        }

        func letGo() async {
            stopped.release()
        }
    }

    @Test func `deletion forgets the sampler's hour even as it goes on reading`() async throws {
        let cpu = CPU()
        let run = try await Run(sources: [cpu])
        try await run.start()
        let provider = await run.wiring.provider
        let metric = MetricID(CPUMetric.usage)
        await run.wiring.start()
        try await run.rig.wait { await provider.latest(of: metric)?.value == .known(0.25) }

        // Any number of fresh readings may arrive before we look again.
        cpu.usage.withLock { $0 = 0.75 }
        #expect(await run.record.erase() == nil)
        let hour = await provider.points(of: metric, since: .distantPast)
        #expect(!hour.contains { $0.value == .known(0.25) })
        _ = await run.owner.stop(.quit)
        await run.wiring.stop(within: .zero)
        await cpu.stopped.wait()
    }

    /// Keep an answer already read from the file on its way to a page through both attempts.
    private static func lateReply(
        _ reader: StoredDays, in set: BrowserSessions, at now: Date, waiting wait: RecordingWait
    ) async throws -> Task<Bool, Never> {
        let source = reader.source(browsers: set) { .init(.observing, since: nil, processesNotRead: .known(0)) }
        let old = try await source.tell(from: nil, at: now)
        try #require(await reader.retainedBytes > 0)
        let delayed = DaySource(browsers: set, coverage: source.coverage, tell: { _, _ in
            await wait.wait()
            return old
        }, state: { await source.state() })
        return Task {
            do {
                _ = try await delayed.tell(from: nil, at: now)
                return false
            } catch {
                return error is CancellationError
            }
        }
    }

    @Test func `rollback preserves the day and the hold, commit forgets every cursor, even twice`() async throws {
        let run = try await Run()
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        try await run.start()
        try await rig.record(1, by: owner, count: 1)
        let days = try #require(rig.last?.days)
        let set = owner.browserSessions
        let browser = SessionID(rawValue: UUID())
        #expect(await set.include([browser], of: set.edition.day))
        let readers = [days.now, days.activity, days.agents, days.network]
        var replies: [Task<Bool, Never>] = []
        var waits: [RecordingWait] = []
        defer { waits.forEach { $0.release() } }
        for reader in readers {
            let wait = RecordingWait()
            waits.append(wait)
            let reply = try await Self.lateReply(reader, in: set, at: rig.time.wallTime(), waiting: wait)
            replies.append(reply)
            try await wait.reached()
        }
        let before = set.edition
        let store = try #require(await owner.started.store)
        rig.apps.answers.withLock { $0.catalog = false }
        #expect(await !owner.listsChanged())
        let hold = try #require(store.flows.hold)
        try rig.execute("CREATE TABLE extra (a INTEGER)")
        #expect(await record.erase() == .other)
        #expect(before.isCurrent && store.flows.hold === hold)
        #expect(set.ids == [browser])
        #expect(try rig.places().flows == 1)
        for reader in readers {
            #expect(await reader.retainedBytes > 0)
        }
        try rig.execute("DROP TABLE extra")
        for number in 1 ... 2 {
            #expect(await record.erase() == nil)
            #expect(set.edition.day == before.day + number)
            #expect(set.ids.isEmpty && store.flows.hold === hold)
            #expect(try rig.places() == .none)
            #expect(try rig.count("SELECT count(*) FROM flow") == 0)
            let last = try #require(try await store.flows.lastErased())
            #expect(await record.standing == .open(deleted: last, leftovers: nil))
        }
        waits.forEach { $0.release() }
        for reply in replies {
            #expect(await reply.value)
        }
        for reader in readers {
            try await rig.wait { await reader.retainedBytes == 0 }
        }
        try await Self.resume(rig, owner)
    }

    private static func resume(_ rig: RecordingRig, _ owner: LiveWiring<RealParts>) async throws {
        rig.apps.answers.withLock { $0.catalog = true }
        #expect(await owner.listsChanged())
        try await rig.record(2, by: owner, count: 1)
        #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        #expect(try rig.count("SELECT count(*) FROM flow WHERE remote_address = x'CB007101'") == 0)
        _ = await owner.stop(.quit)
    }
}

extension RecordingDeletionTests {
    @Test func `a replacement at the record's path is left whole and no deletion is reported`() async throws {
        let other = try RecordingRig()
        let writer = try await other.running()
        try await other.record(2, by: writer, count: 1)
        _ = await writer.stop(.quit)
        try #require(try other.count("PRAGMA wal_checkpoint(TRUNCATE)") == 0)
        let run = try await Run()
        try await run.start()
        try await run.rig.record(1, by: run.owner, count: 1)

        // Move the open file and both companions together. The replacement was closed.
        let files = FileManager.default
        let held = other.folder.appending(path: "held")
        try files.moveItem(at: run.rig.folder, to: held)
        try files.createDirectory(at: run.rig.folder, withIntermediateDirectories: false)
        try files.copyItem(at: other.file, to: run.rig.file)
        #expect(await run.record.erase() == .other)
        #expect(await run.record.standing == .open(deleted: nil, leftovers: nil))
        #expect(files.contentsEqual(atPath: run.rig.file.path, andPath: other.file.path))
        #expect(try run.rig.count("SELECT count(*) FROM flow") == 1)
        try files.moveItem(at: run.rig.folder, to: other.folder.appending(path: "replacement"))
        try files.moveItem(at: held, to: run.rig.folder)
        #expect(try run.rig.count("SELECT count(*) FROM flow") == 1)
        _ = await run.owner.stop(.quit)
    }

    @Test func `an open record needs neither a pipeline nor an answer about browsers to erase`() async throws {
        let run = try await Run()
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        await record.refresh()
        #expect(await record.standing == .opening)
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock { $0.wait = blocked }
        let start = Task { await owner.start() }
        try await blocked.reached()
        #expect(await owner.started.pipeline == nil)
        #expect(await record.erase() == nil)
        #expect(try rig.count("SELECT count(*) FROM flow_progress WHERE erased_at IS NOT NULL") == 1)
        rig.apps.answers.withLock { $0.catalog = false }
        rig.time.clock.pass(.seconds(31))
        await start.value
        #expect(await owner.standing == .noLists)
        #expect(await record.erase() == nil)
        #expect(owner.browserSessions.edition.day == 2)
        _ = await owner.stop(.quit)
        #expect(await record.erase() == .other)
        #expect(await record.standing == .notOpen)
        #expect(owner.browserSessions.edition.day == 2)
    }

    @Test func `a Keep inquiry joins an admitted erase even before the writer can commit`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        try await rig.record(1, by: owner, count: 1)
        let parts = try await UninstallRunTests.Example().make(owner)
        let store = try #require(await owner.started.store)
        let question = RecordingWait()
        var release: (@Sendable () -> Void)?
        defer {
            question.release()
            release?()
        }
        var inquiry: Task<Observed<Bool>, Never>?
        try await rig.whileWriterIsBusy {
            let deletion = Task { await record.erase() }
            try await rig.wait { await owner.deletion != nil }
            release = await rig.holdNextScrub(in: store.flows)
            // Keep the joined inquiry at its browser question until the pipeline has closed the gate.
            rig.apps.answers.withLock { $0.question = question }
            inquiry = Task {
                let answer = await parts.isEarlierDeletionOwed()
                #expect(await owner.deletion == nil)
                return answer
            }
            let cancelled = Task { await parts.isEarlierDeletionOwed() }
            cancelled.cancel()
            #expect(await cancelled.value == .known(true))
            let other = try OpenCopy(beside: rig.file)
            defer { withExtendedLifetime(other) {} }
            #expect(await parts.isAnotherCopyOpen())
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
            #expect(!deletion.isCancelled)
        }
        try await question.reached()
        try await rig.wait { !store.flows.givesFarEnds }
        #expect(await store.flows.isClearingOwed())
        question.release()
        #expect(await inquiry?.value == .known(true))
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)

        release?()
        try await rig.wait { store.flows.givesFarEnds }
        #expect(await !store.flows.isClearingOwed())
        #expect(await parts.isEarlierDeletionOwed() == .known(false))
        _ = await owner.stop(.quit)
    }

    @Test func `a stop joins deletion and cancelling its caller cannot turn a commit into a refusal`() async throws {
        let run = try await Run()
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        try await run.start()
        try await rig.record(1, by: owner, count: 1)
        var deletion: Task<EraseFailure?, Never>?
        var stop: Task<LiveStopped, Never>?
        try await rig.whileWriterIsBusy {
            deletion = Task { await record.erase() }
            try await rig.wait { await owner.deletion != nil }
            deletion?.cancel()
            stop = Task { await owner.stop(.quit) }
            try await rig.wait { await owner.standing == .over }
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        }
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        #expect(await stop?.value == .ended(isRebuildOwed: true))
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)
        #expect(try rig.count("PRAGMA user_version") == 1)
        #expect(try rig.places() == .none)
    }

    @Test func `a list read during deletion waits to save and a newer discovery wins`() async throws {
        let run = try await Run()
        let (rig, owner, record) = (run.rig, run.owner, run.record)
        try await run.start()
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock {
            $0.wait = blocked
            $0.named = .app(RecordingApps.app("First"))
        }
        let first = Task { await owner.listsChanged() }
        try await blocked.reached()
        var deletion: Task<EraseFailure?, Never>?
        try await rig.whileWriterIsBusy {
            deletion = Task { await record.erase() }
            try await rig.wait { await owner.deletion != nil }
            let readings = rig.apps.answers.withLock(\.readings)
            rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("Second")) }
            #expect(await !owner.listsChanged())
            blocked.release()
            #expect(rig.apps.answers.withLock(\.readings) == readings)
            #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        }
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        _ = await first.value
        try await rig.advance { await owner.started.store?.flows.givesFarEnds == true }
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Second'") == 1)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'First'") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `a deletion joins the minute and no other job starts during it`() async throws {
        let blocked = RecordingWait()
        defer { blocked.release() }
        let calls = Mutex(0)
        let run = try await Run { parts in
            let retry = parts.cleanup
            parts.cleanup = { store in
                let number = calls.withLock { count in
                    count += 1
                    return count
                }
                if number == 2 {
                    await blocked.wait()
                }
                await retry(store)
            }
        }
        try await run.start()
        let minute = Task { await run.owner.pullEnded() }
        try await blocked.reached()
        let deletion = Task { await run.record.erase() }
        try await run.rig.wait { await run.owner.deletion != nil }
        await run.owner.pullEnded()
        #expect(calls.withLock(\.self) == 2)
        #expect(try run.rig.count("SELECT count(*) FROM flow_progress WHERE erased_at IS NOT NULL") == 0)
        blocked.release()
        try #require(await deletion.value == nil)
        try await run.rig.advance { await run.owner.standing == .recording }
        await minute.value
        _ = await run.owner.stop(.quit)
    }

    @Test func `the clearing already in the writer ends before deletion`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner) = (run.rig, run.owner)
        try await rig.record(1, by: owner, count: 1)
        let store = try #require(await owner.started.store)
        let list = await LiveBrowsers(owner, choose: { nil }, read: { _ in nil })
        await list.refresh()
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock { $0.wait = blocked }
        let change = Task { await owner.addBrowser(RecordingApps.app()) }
        try await blocked.reached()
        var deletion: Task<EraseFailure?, Never>?
        try await rig.whileWriterIsBusy {
            blocked.release()
            try await rig.wait { store.state.withLock { $0.days != nil } }
            await list.refresh()
            #expect(await list.browsers?.last?.clearing == .underWay)
            deletion = Task { await run.record.erase() }
            try await rig.wait { await owner.deletion != nil }
            #expect(await owner.addBrowser(RecordingApps.app("Other")) == .busy)
            #expect(try rig.places().flows == 1)
        }
        #expect(await change.value == .applied)
        let admitted = try #require(deletion)
        #expect(await admitted.value == nil)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 1)
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `the row follows a rebuild that a reader prevented and a later payment`() async throws {
        let run = try await Run()
        try await run.start()
        let (rig, owner) = (run.rig, run.owner)
        try await rig.record(1, by: owner, count: 1)
        let store = try #require(await owner.started.store)
        try await rig.alongside("BEGIN; SELECT * FROM flow") {
            #expect(await run.record.erase() == nil)
            let time = try #require(try await store.flows.lastErased())
            #expect(await run.record.standing == .open(deleted: time, leftovers: .waiting))
        }
        let time = try #require(try await store.flows.lastErased())
        await store.flows.compactIfOwed()
        await owner.pullEnded()
        try await rig.wait { await run.record.standing == .open(deleted: time, leftovers: nil) }
        _ = await owner.stop(.quit)
    }
}
