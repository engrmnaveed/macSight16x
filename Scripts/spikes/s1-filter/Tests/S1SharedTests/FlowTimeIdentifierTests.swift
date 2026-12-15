// SPDX-License-Identifier: Apache-2.0

import Dispatch
@testable import S1Shared
import Synchronization
import Testing

/// Identification at flow time: the cache, the queue for the background reader, and the wake. `handleNewFlow`'s step
/// is given no reader at all, so no test here can see it read a process: it cannot.
struct FlowTimeIdentifierTests {
    // MARK: The cache

    @Test func `the filter's cache has 4,096 slots, and its two queues 512 each`() {
        #expect(ProcessCache().capacity == 4096)
        #expect(HotIdentifier().report.capacity == 4096)
        #expect(FilterState().hot.report.capacity == 4096)
        #expect(FilterState().hot.report.queueCapacity == 512)
        #expect(IdentificationState().reads.spare.capacity == 512)
    }

    @Test(arguments: [4, 12])
    func `the cache never holds more than its slots, finds what it was given last, and counts what it replaced`(
        bits: Int
    ) {
        var cache = ProcessCache(bits: bits)
        var generator = SeededGenerator(seed: UInt64(bits))
        var replaced = 0
        let insertions = 3 * cache.capacity
        for _ in 0 ..< insertions {
            let key = TokenFacts(
                pid: Int32(truncatingIfNeeded: generator.next()),
                pidVersion: Int32(truncatingIfNeeded: generator.next())
            )
            let value = PathClass(bucket: .curl, shapes: PathShapes(underSystem: true))
            switch cache.insert(key, value) {
            case .inserted: break
            case .present: Issue.record("a key never given before was present")
            case .replacedOldest: replaced += 1
            }
            #expect(cache.value(for: key) == value)
            #expect(cache.held <= cache.capacity)
        }
        #expect(cache.held + replaced == insertions)
        #expect(replaced > 0)
    }

    @Test func `a key given twice is present, and changes nothing`() {
        var cache = ProcessCache(bits: 4)
        let key = TokenFacts(pid: 7, pidVersion: 1)
        #expect(cache.insert(key, PathClass(bucket: .curl)) == .inserted)
        #expect(cache.insert(key, PathClass(bucket: .git)) == .present)
        #expect(cache.value(for: key) == PathClass(bucket: .curl))
        #expect(cache.value(for: TokenFacts(pid: 7, pidVersion: 2)) == nil)
        #expect(cache.held == 1)
    }

    @Test func `when every slot in reach is held, the one put there longest ago is replaced`() {
        // Four slots, each key's reach all four: every insertion competes for the whole table.
        var cache = ProcessCache(bits: 2, probeLimit: 3)
        let keys = (1 ... 6).map { TokenFacts(pid: Int32($0), pidVersion: 1) }
        for key in keys.prefix(4) {
            #expect(cache.insert(key, PathClass(bucket: .curl)) == .inserted)
        }
        #expect(cache.insert(keys[4], PathClass(bucket: .git)) == .replacedOldest)
        #expect(cache.value(for: keys[0]) == nil)
        #expect(keys[1 ... 4].allSatisfy { cache.value(for: $0) != nil })
        #expect(cache.insert(keys[5], PathClass(bucket: .git)) == .replacedOldest)
        #expect(cache.value(for: keys[1]) == nil)
        #expect(keys[2 ... 5].allSatisfy { cache.value(for: $0) != nil })
        #expect(cache.value(for: keys[4]) == PathClass(bucket: .git))
        #expect(cache.held == 4)
    }

    @Test func `a full cache's replacements are counted as evictions when the reader's answers go in`() {
        let harness = Harness(cacheBits: 2)
        for pid in Int32(1) ... 10 {
            harness.state.withLock { $0.hot.learn(TokenFacts(pid: pid, pidVersion: 1), PathClass(bucket: .curl)) }
        }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.capacity == 4)
        #expect(report.entries == 4)
        #expect(report.learned == 10)
        #expect(report.evictions == 6)
    }

    // MARK: Hits, misses and the queue

    @Test func `a miss queues the process with what flow time knows of it, and wakes the reader once`() {
        let harness = Harness()
        let identity = harness.handle(FlowTimeSamples.flow(name: .curl), began: 5000)
        #expect(identity == FlowIdentity(app: .queued))
        #expect(harness.wake.wakes == 1)
        #expect(harness.queued() == [
            QueuedProcess(
                process: FlowTimeSamples.app, startAtFlowTime: .read(FlowTimeSamples.start), name: .curl,
                queuedAt: 5000
            ),
        ])
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.hits == 0)
        #expect(report.misses == 1)
        #expect(report.queued == 1)
        #expect(report.entries == 0)
        // The record carries no class: the pass once a second gives it one.
        let record = harness.state.withLock { $0.batch.added.first }
        #expect(record?.appClass == nil)
        #expect(harness.state.withLock { $0.newFlowWithMissNs.recorded } == 1)
    }

    @Test func `a hit answers from the cache, queues nothing and wakes no one`() {
        let harness = Harness()
        harness.state.withLock { $0.hot.learn(FlowTimeSamples.app, PathClass(bucket: .curl)) }
        let identity = harness.handle(FlowTimeSamples.flow())
        #expect(identity == FlowIdentity(app: .cached(PathClass(bucket: .curl))))
        #expect(harness.wake.wakes == 0)
        #expect(harness.queued().isEmpty)
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.hits == 1)
        #expect(report.misses == 0)
        let record = harness.state.withLock { $0.batch.added.first }
        #expect(record?.appClass == PathClass(bucket: .curl))
        #expect(harness.state.withLock { $0.newFlowWithMissNs.recorded } == 0)
        #expect(harness.state.withLock { $0.newFlowNs.recorded } == 1)
    }

    @Test func `a full queue takes no more: the miss is counted, no one is woken, and the pass still has the flow`() {
        let harness = Harness(queueCapacity: 2)
        let reader = FakeReader()
        var identities: [FlowIdentity] = []
        for pid in Int32(11) ... 13 {
            reader.starts[pid] = .read(FlowTimeSamples.start)
            reader.paths[pid] = .bucket(.curl)
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            identities.append(harness.handle(FlowTimeSamples.flow(app: token, process: token)))
        }
        #expect(identities.map(\.app) == [.queued, .queued, .queueFull])
        #expect(harness.wake.wakes == 2)
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.misses == 3)
        #expect(report.queued == 2)
        #expect(report.queueFull == 1)
        #expect(harness.state.withLock { $0.newFlowWithMissNs.recorded } == 3)
        // The pass reads the queued two first, then reads the third itself, for its flow's bucket.
        harness.pass(reader)
        #expect(reader.pathPids == [11, 12, 13])
        #expect(harness.identification.withLock { $0.buckets[PathBucket.curl.index].flows } == 3)
    }

    @Test func `the state lock is free when the reader is woken, and one flow wakes it once`() {
        let harness = Harness()
        var free: [Bool] = []
        harness.wake.onWake = {
            free.append(harness.state.withLockIfAvailable { _ in true } ?? false)
        }
        _ = harness.handle(FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))))
        #expect(harness.queued().count == 2)
        #expect(free == [true])
    }

    // MARK: Which processes are looked up

    @Test func `the process token is looked up when it names another pid, and no flow queues more than two`() {
        let harness = Harness()
        let process = TokenFacts(pid: 200, pidVersion: 1)
        let both = harness.handle(FlowTimeSamples.flow(process: .present(process), name: .curl), began: 7)
        #expect(both == FlowIdentity(app: .queued, process: .queued))
        // The process token's start is not read at flow time, so it has none, and no name.
        #expect(harness.queued() == [
            QueuedProcess(
                process: FlowTimeSamples.app, startAtFlowTime: .read(FlowTimeSamples.start), name: .curl, queuedAt: 7
            ),
            QueuedProcess(process: process, startAtFlowTime: nil, name: .notRead, queuedAt: 7),
        ])
        // The same pid in another version is the app's own process: looked up once, as the app.
        let samePid = harness.handle(FlowTimeSamples.flow(
            app: .present(TokenFacts(pid: 300, pidVersion: 1)),
            process: .present(TokenFacts(pid: 300, pidVersion: 2))
        ))
        #expect(samePid == FlowIdentity(app: .queued))
        #expect(harness.queued().map(\.process) == [TokenFacts(pid: 300, pidVersion: 1)])
        // No app token: the process token's process is looked up.
        let processOnly = harness.handle(FlowTimeSamples.flow(
            app: .absent, process: .present(TokenFacts(pid: 400, pidVersion: 1)), start: nil, name: .notRead
        ))
        #expect(processOnly == FlowIdentity(process: .queued))
        #expect(harness.queued().map(\.process) == [TokenFacts(pid: 400, pidVersion: 1)])
        // No token at all: nothing is looked up, and no one is woken.
        let wakes = harness.wake.wakes
        let none = harness.handle(FlowTimeSamples.flow(app: .absent, process: .malformed, start: nil, name: .notRead))
        #expect(none == FlowIdentity())
        #expect(harness.queued().isEmpty)
        #expect(harness.wake.wakes == wakes)
    }

    @Test func `a reset sets the flow-time counts to zero, empties the queue and keeps the cache`() {
        let harness = Harness()
        harness.state.withLock { $0.hot.learn(FlowTimeSamples.app, PathClass(bucket: .curl)) }
        let other = TokenRead.present(TokenFacts(pid: 500, pidVersion: 1))
        _ = harness.handle(FlowTimeSamples.flow(app: other, process: other))
        harness.state.withLock { $0.resetCounters() }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.misses == 0)
        #expect(report.queued == 0)
        #expect(report.learned == 0)
        #expect(report.entries == 1)
        #expect(harness.queued().isEmpty)
        #expect(harness.handle(FlowTimeSamples.flow()) == FlowIdentity(app: .cached(PathClass(bucket: .curl))))
    }

    // MARK: Calls at once

    @Test func `the count of running calls goes up and down, and the state keeps the most it saw`() {
        let calls = NewFlowCalls()
        #expect(calls.begin() == 1)
        #expect(calls.begin() == 2)
        calls.end()
        #expect(calls.begin() == 2)
        calls.end()
        calls.end()
        #expect(calls.begin() == 1)
        calls.end()
        var state = FilterState(tableBits: 4, batchCapacity: 8, cacheBits: 2)
        for (index, running) in [1, 3, 2, 1].enumerated() {
            state.recordNewFlow(Samples.flow(key: FlowKey(high: UInt64(index), low: 0)), inFlight: running, began: 0)
        }
        #expect(state.calls == NewFlowCallStats(peakInFlight: 3, overlapping: 2))
        state.resetCounters()
        #expect(state.calls == NewFlowCallStats())
    }

    @Test func `calls from many threads at once leave the count where it began`() {
        let calls = NewFlowCalls()
        let most = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: 2000) { _ in
            let running = calls.begin()
            most.withLock { $0 = max($0, running) }
            calls.end()
        }
        #expect(calls.begin() == 1)
        #expect(most.withLock { $0 } >= 1)
    }
}

/// The values the flow-time tests share.
enum FlowTimeSamples {
    static let start = ProcessStart(seconds: 10, microseconds: 20, parent: 1)
    static let app = TokenFacts(pid: 100, pidVersion: 1)

    /// A flow whose app and process are the same, with its start read as `start`, and its short name's class `name`.
    static func flow(
        app: TokenRead = .present(app),
        process: TokenRead = .present(app),
        start: ProcessRead? = .read(start),
        name: ShortName = .other,
        key: FlowKey = FlowKey(high: 1, low: 2)
    ) -> NewFlow {
        var flow = Samples.flow(key: key, app: app, process: process, start: start)
        flow.appName = name
        return flow
    }
}

/// The filter's locks, as `FilterCore` holds them, and the steps it takes with them: `handleNewFlow`'s, the background
/// reader's run, and the pass once a second. The system, the clock and the wake are stand-ins.
final class Harness: Sendable {
    let state: Mutex<FilterState>
    let identification: Mutex<IdentificationState>
    let buffer: Mutex<PathBuffer>
    let wake = CountingWake()
    private let queueCapacity: Int

    init(cacheBits: Int = 4, queueCapacity: Int = 16, bufferCapacity: Int = 64) {
        self.queueCapacity = queueCapacity
        state = Mutex(FilterState(tableBits: 8, batchCapacity: 64, cacheBits: cacheBits, queueCapacity: queueCapacity))
        identification = Mutex(IdentificationState(batchCapacity: 64, cacheCapacity: 16, queueCapacity: queueCapacity))
        buffer = Mutex(PathBuffer(capacity: bufferCapacity))
    }

    /// Identifies a flow and records it, as `handleNewFlow` does. `began` is when it began.
    func handle(_ flow: NewFlow, began: UInt64 = 0) -> FlowIdentity {
        var flow = flow
        flow.identity = FlowTimeIdentification.identify(flow, began: began, state: state, wake: wake)
        state.withLock { $0.recordNewFlow(flow, began: uptimeNanoseconds()) }
        return flow.identity
    }

    /// The background reader's run, as a wake starts it.
    func readQueued(_ reader: FakeReader) {
        BackgroundWork.readQueued(state: state, identification: identification, buffer: buffer, reader: reader)
    }

    /// The pass once a second.
    func pass(_ reader: FakeReader) {
        BackgroundWork.pass(state: state, identification: identification, buffer: buffer, reader: reader)
    }

    /// Takes what the hot path has queued, oldest first, and leaves its queue empty.
    func queued() -> [QueuedProcess] {
        state.withLock { state in
            var taken = ProcessQueue(capacity: queueCapacity)
            state.hot.takeQueue(into: &taken)
            return (0 ..< taken.filled).map { taken.entry(at: $0) }
        }
    }
}
