// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Synchronization
import Testing

/// The background reader's one rule for reading a process: what it reads, what it caches, and what it counts by
/// short-name class.
struct QueuedReaderTests {
    @Test func `a run reads each queued process once, caches what it confirmed, and the next flow hits at flow time`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.names[100] = .curl
        reader.paths[100] = .bucket(.curl)
        // Two flows of the process before the reader runs: both queued.
        _ = harness.handle(FlowTimeSamples.flow())
        _ = harness.handle(FlowTimeSamples.flow(key: FlowKey(high: 3, low: 4)))
        harness.readQueued(reader)
        #expect(reader.pathPids == [100])
        #expect(reader.startCalls == 2)
        #expect(harness.state.withLock { $0.hot.report.learned } == 1)
        #expect(harness.identification.withLock { $0.identifier.knows(FlowTimeSamples.app) })
        let stats = harness.identification.withLock { $0.reads.stats }
        #expect(stats.runs == 1)
        #expect(stats.taken == 2)
        #expect(stats.largestRun == 2)
        #expect(harness.outcomes(.curl).taken == 1)
        #expect(harness.outcomes(.curl).identified == 1)
        // The second entry was not read, so its name was not either.
        #expect(harness.outcomes(.notRead).alreadyKnown == 1)
        let next = harness.handle(FlowTimeSamples.flow(key: FlowKey(high: 5, low: 6)))
        #expect(next == FlowIdentity(app: .cached(PathClass(bucket: .curl))))
        // The pass puts all three flows in curl's bucket and reads nothing again.
        harness.pass(reader)
        #expect(reader.pathPids == [100])
        let bucket = harness.identification.withLock { $0.buckets[PathBucket.curl.index] }
        #expect(bucket.flows == 3)
        #expect(bucket.bucketAtFlowTime == 1)
        #expect(harness.identification.withLock { $0.reads.stats.runs } == 2)
    }

    @Test func `a first start read that found no process is gone: no path is read, nothing is cached, no class read`() {
        let harness = Harness()
        let reader = FakeReader()
        // By the time of a second read, each pid holds a process again: a path read then would read another process.
        reader.startSequence[100] = [.failed(errno: ESRCH), .read(FlowTimeSamples.start)]
        reader.startSequence[200] = [.failed(errno: ESRCH), .read(FlowTimeSamples.start)]
        reader.names[100] = .curl
        reader.paths[100] = .bucket(.curl)
        reader.paths[200] = .bucket(.git)
        _ = harness.handle(FlowTimeSamples.flow())
        _ = harness.handle(
            FlowTimeSamples.flow(app: .absent, process: FlowTimeSamples.token(200), key: FlowKey(high: 3, low: 4))
        )
        harness.readQueued(reader)
        #expect(reader.pathCalls == 0)
        #expect(reader.startCalls == 2)
        #expect(harness.outcomes(.notRead).gone == 2)
        #expect(harness.outcomes(.curl).taken == 0)
        #expect(!harness.cachedAnywhere(FlowTimeSamples.app))
        #expect(!harness.cachedAnywhere(TokenFacts(pid: 200, pidVersion: 1)))
    }

    @Test func `a refused first start read leaves a read unconfirmed: counted, not cached, and not read again`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.startSequence[100] = [.failed(errno: EPERM)]
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow())
        _ = harness.handle(FlowTimeSamples.flow(key: FlowKey(high: 3, low: 4)))
        harness.readQueued(reader)
        #expect(reader.pathCalls == 1)
        let notRead = harness.outcomes(.notRead)
        #expect(notRead.notConfirmed == 1)
        #expect(notRead.alreadySettled == 1)
        #expect(!harness.cachedAnywhere(FlowTimeSamples.app))
        #expect(harness.state.withLock { $0.hot.report.learned } == 0)
    }

    @Test func `a start that could not be read after the path is unconfirmed, and not cached`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.startSequence[100] = [.read(FlowTimeSamples.start), .failed(errno: ESRCH)]
        reader.names[100] = .curl
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow())
        harness.readQueued(reader)
        #expect(reader.pathCalls == 1)
        #expect(harness.outcomes(.curl).notConfirmed == 1)
        #expect(!harness.cachedAnywhere(FlowTimeSamples.app))
    }

    @Test(arguments: [
        ProcessStart(seconds: 11, microseconds: 20),
        ProcessStart(seconds: 10, microseconds: 21),
        ProcessStart(seconds: 10, microseconds: 19),
    ])
    func `a start that changed across the read, by as little as a microsecond, is a replaced process`(
        after: ProcessStart
    ) {
        let harness = Harness()
        let reader = FakeReader()
        reader.startSequence[100] = [.read(FlowTimeSamples.start), .read(after)]
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow())
        harness.readQueued(reader)
        #expect(harness.outcomes(.other).replaced == 1)
        #expect(!harness.cachedAnywhere(FlowTimeSamples.app))
        #expect(!FlowTimeSamples.start.sameStart(as: after))
        #expect(FlowTimeSamples.start.sameStart(as: ProcessStart(seconds: 10, microseconds: 20)))
    }

    @Test func `path failures are counted by error under their class, never cached, and not read twice`() {
        let harness = Harness()
        let reader = FakeReader()
        for (pid, code) in [(Int32(1), ESRCH), (2, EPERM), (3, EINVAL)] {
            reader.starts[pid] = .read(FlowTimeSamples.start)
            reader.names[pid] = .curl
            reader.paths[pid] = .failed(errno: code)
            for flow in 0 ..< 2 {
                _ = harness.handle(FlowTimeSamples.flow(
                    app: FlowTimeSamples.token(pid),
                    process: FlowTimeSamples.token(pid),
                    key: FlowKey(high: UInt64(pid), low: UInt64(flow))
                ))
            }
        }
        harness.readQueued(reader)
        #expect(reader.pathCalls == 3)
        let curl = harness.outcomes(.curl)
        #expect(curl.taken == 3)
        #expect(curl.gone == 1)
        #expect(curl.denied == 1)
        #expect(curl.otherError == 1)
        #expect(harness.outcomes(.notRead).alreadySettled == 3)
        #expect(harness.identification.withLock { $0.reads.stats.otherLastErrno } == Int64(EINVAL))
        #expect(harness.state.withLock { $0.hot.report.entries } == 0)
        #expect(harness.identification.withLock { $0.identifier.cached } == 0)
    }

    @Test func `entries are counted by the short-name class of the reader's own first start read`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        reader.names[100] = .git
        reader.names[200] = .networkQuality
        _ = harness.handle(FlowTimeSamples.flow(process: FlowTimeSamples.token(200)))
        harness.readQueued(reader)
        #expect(harness.outcomes(.git).identified == 1)
        #expect(harness.outcomes(.networkQuality).identified == 1)
        #expect(harness.outcomes(.other).taken == 0)
        #expect(harness.identification.withLock { $0.reads.stats.byName.map(\.name) } == ShortName.allCases)
    }
}

/// The pass once a second reads nothing of its own: it takes the background reader's answers.
struct BackgroundPassReadsNothingTests {
    @Test func `the pass reads no path: a process the reader found gone stays unidentified, though its pid is back`() {
        let harness = Harness()
        let reader = FakeReader()
        // Gone at the reader's first start read; by the pass, a new process holds the pid.
        reader.startSequence[100] = [.failed(errno: ESRCH)]
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow())
        harness.readQueued(reader)
        harness.pass(reader)
        #expect(reader.pathCalls == 0)
        #expect(reader.startCalls == 1)
        let buckets = harness.identification.withLock { $0.buckets }
        #expect(buckets[PathBucket.notIdentified.index].flows == 1)
        #expect(buckets[PathBucket.curl.index].flows == 0)
        #expect(harness.identification.withLock { $0.identifier.stats.cacheMisses } == 1)
    }

    @Test func `a flow handled while the pass reads is counted by the next pass, from the reader's answer`() {
        let harness = Harness()
        let reader = FakeReader()
        for pid in Int32(1) ... 3 {
            reader.starts[pid] = .read(FlowTimeSamples.start)
            reader.paths[pid] = .bucket(.curl)
        }
        var handled = 0
        reader.onSystemCall = {
            // During the pass's first read, a flow of a process not yet queued.
            guard handled == 0 else {
                return
            }
            handled += 1
            _ = harness.handle(FlowTimeSamples.own(3))
        }
        _ = harness.handle(FlowTimeSamples.own(1))
        _ = harness.handle(FlowTimeSamples.own(2))
        harness.pass(reader)
        let first = harness.identification.withLock { $0.buckets }
        #expect(first[PathBucket.curl.index].flows == 2)
        #expect(first[PathBucket.notIdentified.index].flows == 0)
        harness.pass(reader)
        let second = harness.identification.withLock { $0.buckets }
        #expect(second[PathBucket.curl.index].flows == 3)
        #expect(second[PathBucket.notIdentified.index].flows == 0)
        #expect(reader.pathPids == [1, 2, 3])
    }
}

/// The background reader's runs: its queue, its timer, the one buffer, the locks and the clock.
struct QueuedReaderRunTests {
    @Test func `the reader's queue comes back empty and whole: a full queue taken twice is read once each time`() {
        let capacity = 4
        let harness = Harness(queueCapacity: capacity)
        let reader = FakeReader()
        for round in 0 ..< 3 {
            let pids = (1 ... capacity).map { Int32(round * 10 + $0) }
            for pid in pids {
                reader.starts[pid] = .read(FlowTimeSamples.start)
                let identity = harness.handle(FlowTimeSamples.own(pid))
                #expect(identity == FlowIdentity(app: .queued), "round \(round)")
            }
            harness.readQueued(reader)
            let spare = harness.identification.withLock { $0.reads.spare }
            #expect(spare.filled == 0)
            #expect(spare.capacity == capacity)
            #expect(Array(reader.pathPids.suffix(capacity)) == pids)
        }
        #expect(reader.pathCalls == 3 * capacity)
        #expect(harness.state.withLock { $0.hot.report.queueFull } == 0)
    }

    @Test func `the reader's timer fires every 10 ms, the report says so, and runs that found nothing are counted`() {
        #expect(BackgroundWork.readerIntervalMs == 10)
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        harness.readQueued(reader)
        _ = harness.handle(FlowTimeSamples.flow())
        harness.readQueued(reader)
        harness.readQueued(reader)
        var snapshot = FilterSnapshot()
        harness.identification.withLock { snapshot.fill(from: $0) }
        #expect(snapshot.queuedRead.timerIntervalMs == 10)
        #expect(snapshot.queuedRead.runs == 3)
        #expect(snapshot.queuedRead.emptyRuns == 2)
        harness.identification.withLock { $0.resetCounters() }
        #expect(harness.identification.withLock { $0.reads.stats.timerIntervalMs } == 10)
    }

    @Test func `every read writes into the one buffer, made once, and nothing is copied for a read`() {
        let harness = Harness(bufferCapacity: 96)
        let reader = FakeReader()
        for pid in Int32(1) ... 5 {
            _ = harness.handle(FlowTimeSamples.flow(
                app: FlowTimeSamples.token(pid),
                process: FlowTimeSamples.token(pid + 100),
                key: FlowKey(high: UInt64(pid), low: 0)
            ))
            reader.starts[pid] = .read(FlowTimeSamples.start)
            reader.starts[pid + 100] = .read(FlowTimeSamples.start)
        }
        harness.readQueued(reader)
        #expect(reader.buffers.count == 10)
        #expect(Set(reader.buffers.map(\.base)).count == 1)
        #expect(reader.buffers.allSatisfy { $0.base != nil && $0.count == 96 })
        #expect(harness.buffer.withLock { $0.capacity } == 96)
        // The last read wrote the process token's pid, 105, into the buffer the filter holds, not into a copy.
        #expect(harness.buffer.withLock { $0.lend { $0[0] } } == 105)
    }

    @Test func `the state lock is free during every system call of the reader, so no new flow waits for a read`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        var free: [Bool] = []
        var during: [FlowIdentity] = []
        reader.onSystemCall = {
            let isFree = harness.state.withLockIfAvailable { _ in true } ?? false
            free.append(isFree)
            // A flow handled now, on this thread, would wait for the read if the lock were held: try one only if not.
            guard isFree else {
                return
            }
            let other = FlowTimeSamples.token(Int32(300 + during.count))
            during.append(harness.handle(FlowTimeSamples.flow(
                app: other, process: other, key: FlowKey(high: 9, low: UInt64(during.count))
            )))
        }
        _ = harness.handle(FlowTimeSamples.flow(process: FlowTimeSamples.token(200)))
        harness.readQueued(reader)
        // Each process: its start before, its path, its start after.
        #expect(free.count == 6)
        #expect(!free.contains(false))
        // A flow handled during each of those calls was queued for the next run: it waited for no read.
        #expect(during.count == 6)
        #expect(during.allSatisfy { $0 == FlowIdentity(app: .queued) })
        #expect(harness.queued().count == 6)
    }

    @Test func `each entry is timed from its flow, gone ones too, and each path read alone, on the injected clock`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.clockStart = 10000
        reader.tick = 10
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        _ = harness.handle(FlowTimeSamples.flow(process: FlowTimeSamples.token(200)), began: 4000)
        // A process gone by the reader's first start read: timed, though its path is not read.
        _ = harness.handle(FlowTimeSamples.own(300), began: 5000)
        harness.readQueued(reader)
        // One reading as the reader turns to an entry, two around a path read, ten nanoseconds apart: the app's entry
        // at 10,000 and its path read from 10,010; the process's at 10,030 and from 10,040; the gone one's at 10,060.
        let (pathReads, waits) = harness.identification.withLock { ($0.reads.pathReadNs, $0.reads.flowToReadNs) }
        #expect(pathReads.recorded == 2)
        #expect(pathReads.largest == 10)
        #expect(waits.recorded == 3)
        #expect(waits.largest == 6030)
        #expect(waits.sum == 6000 + 6030 + 5060)
        var snapshot = FilterSnapshot()
        harness.identification.withLock { snapshot.fill(from: $0) }
        #expect(snapshot.pathReadNs.maxNs == 10)
        #expect(snapshot.flowToReadNs.count == snapshot.queuedRead.taken)
        #expect(snapshot.queuedRead.byName[ShortName.other.index].identified == 2)
        #expect(snapshot.queuedRead.byName[ShortName.notRead.index].gone == 1)
    }

    @Test func `a reset sets the reader's counts to zero, and keeps the caches`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        _ = harness.handle(FlowTimeSamples.flow())
        harness.readQueued(reader)
        harness.identification.withLock { $0.resetCounters() }
        let reads = harness.identification.withLock { $0.reads }
        #expect(reads.stats == QueuedReadStats())
        #expect(reads.pathReadNs.recorded == 0)
        #expect(reads.flowToReadNs.recorded == 0)
        #expect(harness.cachedAnywhere(FlowTimeSamples.app))
    }
}

extension Harness {
    /// The reader's outcomes for one short-name class.
    func outcomes(_ name: ShortName) -> ShortNameOutcomes {
        identification.withLock { $0.reads.stats.byName[name.index] }
    }

    /// Whether either cache holds a process.
    func cachedAnywhere(_ process: TokenFacts) -> Bool {
        state.withLock { $0.hot.cache.value(for: process) != nil }
            || identification.withLock { $0.identifier.knows(process) }
    }
}
