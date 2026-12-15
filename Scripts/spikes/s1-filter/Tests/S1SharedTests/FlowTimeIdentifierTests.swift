// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared
import Synchronization
import Testing

/// Identification at flow time: the cache, and the reads on a miss. The system is a stand-in (`FakeReader`), and so
/// is the clock.
struct FlowTimeIdentifierTests {
    // MARK: The cache

    @Test func `the filter's cache has 4,096 slots`() {
        #expect(ProcessCache().capacity == 4096)
        #expect(HotIdentifier().report.capacity == 4096)
        #expect(FilterState().hot.report.capacity == 4096)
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

    @Test func `the identifier counts a full cache's replacements as evictions`() {
        let harness = Harness(cacheBits: 2)
        let reader = FakeReader()
        for pid in Int32(1) ... 10 {
            reader.starts[pid] = .read(FlowTimeSamples.start)
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            _ = harness.handle(FlowTimeSamples.flow(app: token, process: token), reader: reader)
        }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.capacity == 4)
        #expect(report.entries == 4)
        #expect(report.misses == 10)
        #expect(report.evictions == 6)
    }

    // MARK: Hits and misses

    @Test func `a miss reads the path once and caches it, and the next flow of the process reads nothing`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.curl)
        let first = harness.handle(FlowTimeSamples.flow(), reader: reader)
        #expect(first.app == .read(PathClass(bucket: .curl), confirmed: true, FlowTimeCost(pathNs: 0, missNs: 0)))
        #expect(first.process == nil)
        let second = harness.handle(FlowTimeSamples.flow(key: FlowKey(high: 3, low: 4)), reader: reader)
        #expect(second == FlowIdentity(app: .cached(PathClass(bucket: .curl))))
        #expect(reader.pathCalls == 1)
        #expect(reader.startCalls == 1)
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.hits == 1)
        #expect(report.misses == 1)
        #expect(report.pathRead == 1)
        #expect(report.entries == 1)
        let records = harness.state.withLock { Array($0.batch.added) }
        #expect(records.map(\.appClass) == [PathClass(bucket: .curl), PathClass(bucket: .curl)])
    }

    @Test func `a failed read is counted by its error and not cached, so the next flow reads again`() {
        let harness = Harness()
        let reader = FakeReader()
        for (pid, code) in [(Int32(1), ESRCH), (2, EPERM), (3, EINVAL)] {
            reader.paths[pid] = .failed(errno: code)
            let token = TokenRead.present(TokenFacts(pid: pid, pidVersion: 1))
            for _ in 0 ..< 2 {
                let identity = harness.handle(FlowTimeSamples.flow(app: token, process: token), reader: reader)
                guard case .failed(errno: code, _)? = identity.app else {
                    Issue.record("expected a failed read of \(pid), got \(String(describing: identity.app))")
                    continue
                }
            }
        }
        #expect(reader.pathCalls == 6)
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.entries == 0)
        #expect(report.hits == 0)
        #expect(report.misses == 6)
        #expect(report.pathGone == 2)
        #expect(report.pathDenied == 2)
        #expect(report.pathOtherError == 2)
        #expect(report.pathOtherLastErrno == Int64(EINVAL))
        // A failure leaves the record without a class, for the background pass to try.
        let records = harness.state.withLock { Array($0.batch.added) }
        #expect(records.allSatisfy { $0.appClass == nil })
    }

    // MARK: The process changing hands

    @Test func `a start that changed across the path read is a replaced process: not identified, not cached`() {
        let harness = Harness()
        let reader = FakeReader()
        // The flow's facts read the start before; the read after the path gives another start.
        reader.startSequence[100] = [.read(ProcessStart(seconds: 11, microseconds: 0, parent: 1))]
        reader.paths[100] = .bucket(.curl)
        let identity = harness.handle(FlowTimeSamples.flow(), reader: reader)
        guard case .replaced? = identity.app else {
            Issue.record("expected replaced, got \(String(describing: identity.app))")
            return
        }
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.replaced == 1)
        #expect(report.pathRead == 1)
        #expect(report.entries == 0)
        let record = harness.state.withLock { $0.batch.added.first }
        #expect(record?.appClass == PathClass(bucket: .notIdentified))
    }

    @Test func `the process token's start is read before its path, so a change there is seen too`() {
        let harness = Harness()
        let reader = FakeReader()
        let process = TokenFacts(pid: 200, pidVersion: 1)
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.startSequence[200] = [
            .read(ProcessStart(seconds: 30, microseconds: 0, parent: 1)),
            .read(ProcessStart(seconds: 31, microseconds: 0, parent: 1)),
        ]
        let identity = harness.handle(FlowTimeSamples.flow(process: .present(process)), reader: reader)
        guard case .replaced? = identity.process else {
            Issue.record("expected replaced, got \(String(describing: identity.process))")
            return
        }
        #expect(reader.startCalls == 3)
    }

    @Test func `a start that could not be read after the path read gives the flow its class, uncached`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.paths[100] = .bucket(.curl)
        let identity = harness.handle(FlowTimeSamples.flow(), reader: reader)
        #expect(identity.app == .read(PathClass(bucket: .curl), confirmed: false, FlowTimeCost(pathNs: 0, missNs: 0)))
        let report = harness.state.withLock { $0.hot.report }
        #expect(report.notConfirmed == 1)
        #expect(report.entries == 0)
        let record = harness.state.withLock { $0.batch.added.first }
        #expect(record?.appClass == PathClass(bucket: .curl))
    }

    @Test func `a process given a new parent between the two reads is the same process`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(ProcessStart(seconds: 10, microseconds: 20, parent: 99))
        reader.paths[100] = .bucket(.curl)
        let identity = harness.handle(FlowTimeSamples.flow(), reader: reader)
        #expect(identity.app == .read(PathClass(bucket: .curl), confirmed: true, FlowTimeCost(pathNs: 0, missNs: 0)))
        #expect(harness.state.withLock { $0.hot.report.entries } == 1)
    }

    // MARK: Which processes are read

    @Test func `the process token is read when it names another pid, and never more than two paths per flow`() {
        let harness = Harness()
        let reader = FakeReader()
        reader.starts[100] = .read(FlowTimeSamples.start)
        reader.starts[200] = .read(FlowTimeSamples.start)
        reader.paths[100] = .bucket(.safari)
        reader.paths[200] = .bucket(.webKit)
        let both = harness.handle(
            FlowTimeSamples.flow(process: .present(TokenFacts(pid: 200, pidVersion: 1))),
            reader: reader
        )
        #expect(reader.pathPids == [100, 200])
        #expect(both.process == .read(PathClass(bucket: .webKit), confirmed: true, FlowTimeCost(pathNs: 0, missNs: 0)))
        // The same pid in another version is the app's own process: read once, as the app.
        let samePid = harness.handle(
            FlowTimeSamples.flow(
                app: .present(TokenFacts(pid: 300, pidVersion: 1)),
                process: .present(TokenFacts(pid: 300, pidVersion: 2))
            ),
            reader: reader
        )
        #expect(samePid.process == nil)
        #expect(reader.pathPids == [100, 200, 300])
        // No app token: the process token's process is read.
        reader.starts[400] = .read(FlowTimeSamples.start)
        let processOnly = harness.handle(
            FlowTimeSamples.flow(app: .absent, process: .present(TokenFacts(pid: 400, pidVersion: 1)), start: nil),
            reader: reader
        )
        #expect(processOnly.app == nil)
        #expect(reader.pathPids == [100, 200, 300, 400])
        // No token at all: nothing is read.
        let none = harness.handle(FlowTimeSamples.flow(app: .absent, process: .malformed, start: nil), reader: reader)
        #expect(none == FlowIdentity())
        #expect(reader.pathPids.count == 4)
    }
}

/// The values the flow-time tests share.
enum FlowTimeSamples {
    static let start = ProcessStart(seconds: 10, microseconds: 20, parent: 1)
    static let app = TokenFacts(pid: 100, pidVersion: 1)

    /// A flow whose app and process are the same, with its start read as `start`.
    static func flow(
        app: TokenRead = .present(app),
        process: TokenRead = .present(app),
        start: ProcessRead? = .read(start),
        key: FlowKey = FlowKey(high: 1, low: 2)
    ) -> NewFlow {
        Samples.flow(key: key, app: app, process: process, start: start)
    }
}

/// The filter's two locks, as `FilterCore` holds them, and the steps `handleNewFlow` takes with them.
final class Harness: Sendable {
    let state: Mutex<FilterState>
    let buffer: Mutex<PathBuffer>

    init(cacheBits: Int = 4, bufferCapacity: Int = 64) {
        state = Mutex(FilterState(tableBits: 8, batchCapacity: 64, cacheBits: cacheBits))
        buffer = Mutex(PathBuffer(capacity: bufferCapacity))
    }

    func identify(_ flow: NewFlow, reader: FakeReader) -> FlowIdentity {
        FlowTimeIdentification.identify(flow, state: state, buffer: buffer, reader: reader)
    }

    /// Identifies a flow and records it, as `handleNewFlow` does.
    func handle(_ flow: NewFlow, reader: FakeReader) -> FlowIdentity {
        var flow = flow
        flow.identity = identify(flow, reader: reader)
        state.withLock { $0.recordNewFlow(flow, began: uptimeNanoseconds()) }
        return flow.identity
    }
}
