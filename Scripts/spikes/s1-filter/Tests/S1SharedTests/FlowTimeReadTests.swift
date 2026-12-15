// SPDX-License-Identifier: Apache-2.0

import Dispatch
@testable import S1Shared
import Synchronization
import Testing

/// Identification at flow time: the one buffer, the locks, what a read costs on the injected clock, and how many calls
/// ran at once.
struct FlowTimeReadTests {
    // MARK: The buffer and the locks

    @Test func `every read writes into the one buffer, made once, and nothing is copied for a call`() {
        let harness = Harness(bufferCapacity: 96)
        let reader = FakeReader()
        for pid in Int32(1) ... 5 {
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            _ = harness.handle(
                FlowTimeSamples.flow(app: token, process: .present(TokenFacts(pid: pid + 100, pidVersion: 1))),
                reader: reader
            )
        }
        #expect(reader.buffers.count == 10)
        #expect(Set(reader.buffers.map(\.base)).count == 1)
        #expect(reader.buffers.allSatisfy { $0.base != nil && $0.count == 96 })
        #expect(harness.buffer.withLock { $0.capacity } == 96)
        // The last read wrote the process token's pid, 105, into the buffer the filter holds, not into a copy.
        #expect(harness.buffer.withLock { $0.lend { $0[0] } } == 105)
    }

    @Test func `the state lock is free during every system call`() {
        let harness = Harness()
        let reader = FakeReader()
        var free: [Bool] = []
        reader.onSystemCall = {
            free.append(harness.state.withLockIfAvailable { _ in true } ?? false)
        }
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        _ = harness.handle(FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))), reader: reader)
        // The app: its path and its start after; the process: its start before, its path, its start after.
        #expect(free.count == 5)
        #expect(!free.contains(false))
    }

    @Test func `a call that finds the buffer in use waits for nothing and leaves the flow to the background pass`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        var flow = FlowTimeSamples.flow()
        flow.identity = harness.buffer.withLock { _ in harness.identify(flow, reader: reader) }
        #expect(flow.identity == FlowIdentity(app: .busy))
        #expect(reader.pathCalls == 0)
        #expect(reader.startCalls == 0)
        harness.state.withLock { $0.recordNewFlow(flow, began: uptimeNanoseconds()) }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.busy == 1)
        #expect(report.misses == 1)
        #expect(report.entries == 0)
        var identification = IdentificationState(batchCapacity: 64, cacheCapacity: 8)
        harness.state.withLock { swap(&$0.batch, &identification.spare) }
        identification.identifySpare(reader: reader)
        let curl = identification.buckets[PathBucket.curl.index]
        #expect(curl.flows == 1)
        #expect(curl.bucketAtFlowTime == 0)
        #expect(reader.pathPids.first == 100)
    }

    // MARK: What it costs, and calls at once

    @Test func `each read is timed on the injected clock: the path read alone, and the whole miss`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.tick = 10
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        let identity = harness.handle(
            FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))), reader: reader
        )
        // Each read takes four clock readings, ten nanoseconds apart: the miss's start, the path read's start and end,
        // and the miss's end.
        let cost = FlowTimeCost(pathNs: 10, missNs: 30)
        #expect(identity.app == .read(PathClass(bucket: .other), confirmed: true, cost))
        #expect(identity.process == .read(PathClass(bucket: .other), confirmed: true, cost))
        let (pathReads, misses, withRead) = harness.state.withLock {
            ($0.hot.pathReadNs, $0.hot.missNs, $0.newFlowWithReadNs)
        }
        #expect(pathReads.recorded == 2)
        #expect(pathReads.largest == 10)
        #expect(misses.largest == 30)
        #expect(withRead.recorded == 1)
        var snapshot = FilterSnapshot()
        harness.state.withLock { snapshot.fill(from: $0) }
        #expect(snapshot.pathReadNs.maxNs == 10)
        #expect(snapshot.missNs.maxNs == 30)
        #expect(snapshot.flowTime.pathRead == 2)
        // A flow that only hits the cache adds to `newFlowNs` alone.
        _ = harness.handle(FlowTimeSamples.flow(key: FlowKey(high: 9, low: 9)), reader: reader)
        #expect(harness.state.withLock { $0.newFlowWithReadNs.recorded } == 1)
        #expect(harness.state.withLock { $0.newFlowNs.recorded } == 2)
    }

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

    @Test func `a reset sets the flow-time counts to zero and keeps the cache`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        _ = harness.handle(FlowTimeSamples.flow(), reader: reader)
        harness.state.withLock { $0.resetCounters() }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.misses == 0)
        #expect(report.pathRead == 0)
        #expect(report.entries == 1)
        #expect(harness.state.withLock { $0.hot.pathReadNs.recorded } == 0)
        let again = harness.handle(FlowTimeSamples.flow(), reader: reader)
        #expect(again == FlowIdentity(app: .cached(PathClass(bucket: .other))))
    }
}
