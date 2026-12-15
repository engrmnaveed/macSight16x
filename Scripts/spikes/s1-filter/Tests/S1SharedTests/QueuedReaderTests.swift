// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Synchronization
import Testing

/// The background reader: what it reads and caches, what it counts by short-name class, the one buffer, the locks, and
/// what a read costs on the injected clock.
struct QueuedReaderTests {
    private static func outcomes(_ harness: Harness, _ name: ShortName) -> ShortNameOutcomes {
        harness.identification.withLock { $0.reads.stats.byName[name.index] }
    }

    private static func cachedAnywhere(_ harness: Harness, _ process: TokenFacts) -> Bool {
        harness.state.withLock { $0.hot.cache.value(for: process) != nil }
            || harness.identification.withLock { $0.identifier.knows(process) }
    }

    // MARK: What it reads and caches

    @Test func `a run reads each queued process once, caches what it confirmed, and the next flow hits at flow time`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        // Two flows of the process before the reader runs: both queued.
        _ = harness.handle(FlowTimeSamples.flow(name: .curl))
        _ = harness.handle(FlowTimeSamples.flow(name: .curl, key: FlowKey(high: 3, low: 4)))
        harness.readQueued(reader)
        #expect(reader.pathPids == [100])
        #expect(harness.state.withLock { $0.hot.report.learned } == 1)
        #expect(harness.identification.withLock { $0.identifier.knows(FlowTimeSamples.app) })
        let stats = harness.identification.withLock { $0.reads.stats }
        #expect(stats.runs == 1)
        #expect(stats.taken == 2)
        #expect(stats.largestRun == 2)
        let curl = Self.outcomes(harness, .curl)
        #expect(curl.taken == 2)
        #expect(curl.identified == 1)
        #expect(curl.alreadyKnown == 1)
        let next = harness.handle(FlowTimeSamples.flow(name: .curl, key: FlowKey(high: 5, low: 6)))
        #expect(next == FlowIdentity(app: .cached(PathClass(bucket: .curl))))
        // The pass puts all three flows in curl's bucket and reads nothing again.
        harness.pass(reader)
        #expect(reader.pathPids == [100])
        let bucket = harness.identification.withLock { $0.buckets[PathBucket.curl.index] }
        #expect(bucket.flows == 3)
        #expect(bucket.bucketAtFlowTime == 1)
        #expect(harness.identification.withLock { $0.reads.stats.runs } == 2)
    }

    @Test func `a start read that found no process is gone: its path is not read, and nothing is cached`() {
        let harness = Harness()
        let reader = FakeReader()
        // By the time the reader runs, each pid holds a process again: a path read now would read another process.
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        reader.startSequence[200] = [.failed(errno: ESRCH), .read(FlowTimeSamples.start)]
        reader.paths[200] = .bucket(.git)
        // The app's start failed at flow time; the process token's, first read by the reader, fails there.
        _ = harness.handle(FlowTimeSamples.flow(start: .failed(errno: ESRCH), name: .notRead))
        _ = harness.handle(FlowTimeSamples.flow(
            app: .absent, process: .present(TokenFacts(pid: 200, pidVersion: 1)), start: nil, name: .notRead
        ))
        harness.readQueued(reader)
        #expect(reader.pathCalls == 0)
        #expect(Self.outcomes(harness, .notRead).gone == 2)
        #expect(!Self.cachedAnywhere(harness, FlowTimeSamples.app))
        #expect(!Self.cachedAnywhere(harness, TokenFacts(pid: 200, pidVersion: 1)))
    }

    @Test func `a refused start read leaves a read unconfirmed: counted, not cached, and not read again`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow(start: .failed(errno: EPERM), name: .notRead))
        _ = harness.handle(FlowTimeSamples.flow(
            start: .failed(errno: EPERM), name: .notRead, key: FlowKey(high: 3, low: 4)
        ))
        harness.readQueued(reader)
        #expect(reader.pathCalls == 1)
        let notRead = Self.outcomes(harness, .notRead)
        #expect(notRead.notConfirmed == 1)
        #expect(notRead.alreadySettled == 1)
        #expect(!Self.cachedAnywhere(harness, FlowTimeSamples.app))
        #expect(harness.state.withLock { $0.hot.report.learned } == 0)
    }

    @Test func `a start that could not be read after the path is unconfirmed, and not cached`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow(name: .curl))
        harness.readQueued(reader)
        #expect(reader.pathCalls == 1)
        #expect(Self.outcomes(harness, .curl).notConfirmed == 1)
        #expect(!Self.cachedAnywhere(harness, FlowTimeSamples.app))
    }

    @Test func `a start that changed across the read is a replaced process: not cached`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(ProcessStart(seconds: 11, microseconds: 0, parent: 1))
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow(name: .curl))
        harness.readQueued(reader)
        #expect(Self.outcomes(harness, .curl).replaced == 1)
        #expect(!Self.cachedAnywhere(harness, FlowTimeSamples.app))
    }

    @Test func `the process token's start is read by the reader before its path, so a change there is seen too`() {
        let harness = Harness()
        let reader = FakeReader()
        let process = TokenFacts(pid: 200, pidVersion: 1)
        reader.startSequence[200] = [
            .read(ProcessStart(seconds: 30, microseconds: 0, parent: 1)),
            .read(ProcessStart(seconds: 31, microseconds: 0, parent: 1)),
        ]
        _ = harness.handle(FlowTimeSamples.flow(app: .absent, process: .present(process), start: nil, name: .notRead))
        harness.readQueued(reader)
        #expect(reader.startCalls == 2)
        #expect(Self.outcomes(harness, .other).replaced == 1)
        #expect(!Self.cachedAnywhere(harness, process))
    }

    @Test func `a process given a new parent between the two reads is the same process`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(ProcessStart(seconds: 10, microseconds: 20, parent: 99))
        reader.paths[100] = .bucket(.curl)
        _ = harness.handle(FlowTimeSamples.flow(name: .curl))
        harness.readQueued(reader)
        #expect(Self.outcomes(harness, .curl).identified == 1)
        #expect(Self.cachedAnywhere(harness, FlowTimeSamples.app))
    }

    @Test func `path failures are counted by error under their class, never cached, and not read twice`() {
        let harness = Harness()
        let reader = FakeReader()
        for (pid, code) in [(Int32(1), ESRCH), (2, EPERM), (3, EINVAL)] {
            reader.starts[pid] = .read(FlowTimeSamples.start)
            reader.paths[pid] = .failed(errno: code)
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            for flow in 0 ..< 2 {
                _ = harness.handle(FlowTimeSamples.flow(
                    app: token, process: token, name: .curl, key: FlowKey(high: UInt64(pid), low: UInt64(flow))
                ))
            }
        }
        harness.readQueued(reader)
        #expect(reader.pathCalls == 3)
        let curl = Self.outcomes(harness, .curl)
        #expect(curl.taken == 6)
        #expect(curl.gone == 1)
        #expect(curl.denied == 1)
        #expect(curl.otherError == 1)
        #expect(curl.alreadySettled == 3)
        #expect(harness.identification.withLock { $0.reads.stats.otherLastErrno } == Int64(EINVAL))
        #expect(harness.state.withLock { $0.hot.report.entries } == 0)
        #expect(harness.identification.withLock { $0.identifier.cached } == 0)
    }

    @Test func `entries are counted by short-name class: the app's from flow time, the process's from the reader`() {
        let harness = Harness()
        let reader = FakeReader()
        let process = TokenFacts(pid: 200, pidVersion: 1)
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        reader.names[100] = .git
        reader.names[200] = .networkQuality
        _ = harness.handle(FlowTimeSamples.flow(process: .present(process), name: .curl))
        harness.readQueued(reader)
        #expect(Self.outcomes(harness, .curl).identified == 1)
        #expect(Self.outcomes(harness, .networkQuality).identified == 1)
        #expect(Self.outcomes(harness, .git).taken == 0)
        #expect(harness.identification.withLock { $0.reads.stats.byName.map(\.name) } == ShortName.allCases)
    }

    // MARK: The one buffer, the locks and the clock

    @Test func `every read writes into the one buffer, made once, and nothing is copied for a read`() {
        let harness = Harness(bufferCapacity: 96)
        let reader = FakeReader()
        for pid in Int32(1) ... 5 {
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            _ = harness.handle(
                FlowTimeSamples.flow(app: token, process: .present(TokenFacts(pid: pid + 100, pidVersion: 1)))
            )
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
            let other = TokenRead.present(TokenFacts(pid: Int32(300 + during.count), pidVersion: 1))
            during.append(harness.handle(FlowTimeSamples.flow(
                app: other, process: other, key: FlowKey(high: 9, low: UInt64(during.count))
            )))
        }
        _ = harness.handle(FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))))
        harness.readQueued(reader)
        // The app: its path and its start after; the process: its start before, its path, its start after.
        #expect(free.count == 5)
        #expect(!free.contains(false))
        // A flow handled during each of those calls was queued for the next run: it waited for no read.
        #expect(during.count == 5)
        #expect(during.allSatisfy { $0 == FlowIdentity(app: .queued) })
        #expect(harness.queued().count == 5)
    }

    @Test func `each read is timed on the injected clock: the path read alone, and the time from the flow to it`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.clockStart = 10000
        reader.tick = 10
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        _ = harness.handle(FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))), began: 4000)
        harness.readQueued(reader)
        // Two clock readings a read, ten nanoseconds apart: the app's path read from 10,000, the process's from 10,020.
        let (pathReads, waits) = harness.identification.withLock { ($0.reads.pathReadNs, $0.reads.flowToReadNs) }
        #expect(pathReads.recorded == 2)
        #expect(pathReads.largest == 10)
        #expect(waits.recorded == 2)
        #expect(waits.largest == 6020)
        #expect(waits.sum == 6000 + 6020)
        var snapshot = FilterSnapshot()
        harness.identification.withLock { snapshot.fill(from: $0) }
        #expect(snapshot.pathReadNs.maxNs == 10)
        #expect(snapshot.flowToReadNs.maxNs == 6020)
        #expect(snapshot.queuedRead.byName[ShortName.other.index].identified == 2)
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
        #expect(Self.cachedAnywhere(harness, FlowTimeSamples.app))
    }
}
