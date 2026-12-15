// SPDX-License-Identifier: Apache-2.0

import Darwin
import Synchronization

// Identification at flow time (finding F1 of session 1, ruling D7: always on). A process that makes one connection and
// ends, as curl does, is gone before a pass that runs after the fact can read it. So `handleNewFlow` itself looks the
// flow's processes up in a fixed cache, and on a miss reads the process's path with `proc_pidpath`, puts it in a bucket
// and caches the answer.
//
// A measurement, not yet a design (ruling C3). Whether `proc_pidpath` can touch the disk, or wait, is not documented
// (**Verify**): it is in the hot path in this spike so that its cost can be measured on the test Mac, with its largest
// time as well as its percentiles. If a miss can cost a millisecond, the product identifies off the hot path instead.
//
// What it keeps: the bucket and four shape Booleans per process, keyed by pid and pid version, in memory only. The path
// is read into the filter's one buffer, compared with fixed text in place, and left there to be written over by the
// next read. No path, name, pid or token goes into a report, a log line or anything sent: only counts, buckets and
// histograms leave the filter (ReportSchema.swift).

/// What one read cost, in nanoseconds on the hot path's clock.
struct FlowTimeCost: Sendable, Equatable {
    /// The `proc_pidpath` call alone.
    var pathNs: UInt64
    /// Everything the miss added for this process: the start reads around the path read, the path read and the
    /// comparison with fixed text.
    var missNs: UInt64
}

/// What the flow-time identifier made of one of a flow's processes.
enum FlowTimeResult: Sendable, Equatable {
    /// The cache knew the process.
    case cached(PathClass)
    /// The path was read and classified. `confirmed` when the process's start read the same just before and just after
    /// the path read; only then is the answer cached.
    case read(PathClass, confirmed: Bool, FlowTimeCost)
    /// The process's start changed across the path read: the pid changed hands, and the path says nothing about the
    /// flow.
    case replaced(FlowTimeCost)
    /// The path could not be read. Never cached.
    case failed(errno: Int32, FlowTimeCost)
    /// Another call was reading a path into the one buffer at that moment. This call did not wait for it: the flow is
    /// left to the background pass.
    case busy

    /// Whether this result read a path.
    var readAPath: Bool {
        switch self {
        case .read, .replaced, .failed: true
        case .cached, .busy: false
        }
    }
}

/// What the flow-time identifier made of a flow's processes. Small values only.
struct FlowIdentity: Sendable, Equatable {
    /// The app token's process, when the flow had an app token.
    var app: FlowTimeResult?
    /// The process token's process, when the flow had a process token and it named another pid than the app token's.
    var process: FlowTimeResult?

    /// Whether identifying the flow read at least one path.
    var readAPath: Bool {
        app?.readAPath == true || process?.readAPath == true
    }
}

/// The one buffer the flow-time identifier reads paths into (ruling C2): made once, when the filter starts, and lent to
/// every read. It cannot be copied, so lending it never copies its bytes, and a read allocates nothing.
struct PathBuffer: ~Copyable, Sendable {
    private var bytes: [UInt8]

    /// A buffer of `capacity` bytes. The filter's holds `ProcessReader.pathCapacity`, the most `proc_pidpath` writes.
    init(capacity: Int = ProcessReader.pathCapacity) {
        bytes = Array(repeating: 0, count: max(1, capacity))
    }

    var capacity: Int {
        bytes.count
    }

    /// Lends the buffer's bytes to `body`, which may write anywhere in them and must not keep them.
    mutating func lend<Result>(_ body: (UnsafeMutableBufferPointer<UInt8>) -> Result) -> Result {
        bytes.withUnsafeMutableBufferPointer { body($0) }
    }
}

/// What the flow-time identifier keeps, inside `FilterState`, behind the filter's `state` lock: the cache, its counts
/// and the histograms of what its reads cost. Every method does bounded work, allocates nothing and makes no system
/// call; the reads themselves happen outside the lock (`FlowTimeIdentification`).
struct HotIdentifier: Sendable {
    private(set) var cache: ProcessCache
    private var stats = FlowTimeStats()
    /// `proc_pidpath` alone, for every path read, failed ones too.
    private(set) var pathReadNs = Log2Histogram()
    /// Everything a miss added for one process (`FlowTimeCost.missNs`).
    private(set) var missNs = Log2Histogram()

    init(cacheBits: Int = 12) {
        cache = ProcessCache(bits: cacheBits)
    }

    /// The class cached for a process, if any. Counts nothing: `note` counts the result.
    func known(_ process: TokenFacts) -> PathClass? {
        cache.value(for: process)
    }

    /// Counts what identifying a process gave, caches a confirmed read, and gives the class the flow's record carries:
    /// `nil` when nothing was asked or the answer is left to the background pass.
    mutating func note(_ result: FlowTimeResult?, for process: TokenFacts) -> PathClass? {
        guard let result else {
            return nil
        }
        switch result {
        case let .cached(found):
            stats.hits &+= 1
            return found
        case let .read(found, confirmed, cost):
            stats.misses &+= 1
            stats.pathRead &+= 1
            record(cost)
            if confirmed {
                if cache.insert(process, found) == .replacedOldest {
                    stats.evictions &+= 1
                }
            } else {
                stats.notConfirmed &+= 1
            }
            return found
        case let .replaced(cost):
            stats.misses &+= 1
            stats.pathRead &+= 1
            stats.replaced &+= 1
            record(cost)
            return PathClass(bucket: .notIdentified)
        case let .failed(errno: code, cost):
            stats.misses &+= 1
            countFailure(code)
            record(cost)
            return nil
        case .busy:
            stats.misses &+= 1
            stats.busy &+= 1
            return nil
        }
    }

    private mutating func record(_ cost: FlowTimeCost) {
        pathReadNs.record(cost.pathNs)
        missNs.record(cost.missNs)
    }

    private mutating func countFailure(_ code: Int32) {
        switch code {
        case ESRCH: stats.pathGone &+= 1
        case EPERM: stats.pathDenied &+= 1
        default:
            stats.pathOtherError &+= 1
            stats.pathOtherLastErrno = Int64(code)
        }
    }

    /// Sets the counts and histograms back to zero. The cache stays.
    mutating func resetCounters() {
        stats = FlowTimeStats()
        pathReadNs = Log2Histogram()
        missNs = Log2Histogram()
    }

    /// The counts as a report holds them, with the cache's size now.
    var report: FlowTimeStats {
        var report = stats
        report.capacity = UInt64(cache.capacity)
        report.entries = UInt64(cache.held)
        return report
    }
}

/// The flow-time identifier's steps, in the order `handleNewFlow` takes them.
enum FlowTimeIdentification {
    /// Identifies the processes of a flow: the app token's, and the process token's when it names another pid. At most
    /// two path reads, one per process.
    ///
    /// 1. Takes the `state` lock once, to look both processes up in the cache, and lets it go.
    /// 2. If either missed, tries the buffer's lock, without waiting: if another call holds it, both misses are `busy`.
    ///    Holding only the buffer's lock, for each miss: reads the start (the app's was read before, with the flow's
    ///    facts), reads the path into the buffer, puts it in a bucket, and reads the start again.
    ///
    /// The `state` lock is never held across a system call, and nothing here waits for another call. What it found is
    /// counted, and cached, under the `state` lock with the rest of the flow (`FilterState.recordNewFlow`).
    static func identify(
        _ flow: NewFlow,
        state: borrowing Mutex<FilterState>,
        buffer: borrowing Mutex<PathBuffer>,
        reader: some FlowTimeReading
    ) -> FlowIdentity {
        let app = flow.appToken.facts
        let process = flow.processToken.facts.flatMap { process in
            process.pid == app?.pid ? nil : process
        }
        guard app != nil || process != nil else {
            return FlowIdentity()
        }
        let known = state.withLock { state in
            (app: app.flatMap { state.hot.known($0) }, process: process.flatMap { state.hot.known($0) })
        }
        var identity = FlowIdentity(
            app: known.app.map { FlowTimeResult.cached($0) },
            process: known.process.map { FlowTimeResult.cached($0) }
        )
        let appMiss = known.app == nil ? app : nil
        let processMiss = known.process == nil ? process : nil
        guard appMiss != nil || processMiss != nil else {
            return identity
        }
        let reads = buffer.withLockIfAvailable { buffer in
            buffer.lend { bytes in
                (
                    app: appMiss.map { read($0, startBefore: flow.start, into: bytes, reader: reader) },
                    process: processMiss.map { read($0, startBefore: nil, into: bytes, reader: reader) }
                )
            }
        }
        if appMiss != nil {
            identity.app = reads?.app ?? .busy
        }
        if processMiss != nil {
            identity.process = reads?.process ?? .busy
        }
        return identity
    }

    /// Reads one process's path into the buffer and classifies it, between two reads of its start. `startBefore` is a
    /// start already read for it, if there is one.
    static func read(
        _ process: TokenFacts,
        startBefore: ProcessRead?,
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some FlowTimeReading
    ) -> FlowTimeResult {
        let began = reader.nanoseconds()
        let before = startBefore ?? reader.start(of: process.pid)
        let pathBegan = reader.nanoseconds()
        let path = reader.pathClass(of: process.pid, into: bytes)
        let pathEnded = reader.nanoseconds()
        let pathNs = elapsed(from: pathBegan, to: pathEnded)
        switch path {
        case let .failed(errno: code):
            return .failed(errno: code, FlowTimeCost(pathNs: pathNs, missNs: elapsed(from: began, to: pathEnded)))
        case let .classified(found):
            let after = reader.start(of: process.pid)
            let cost = FlowTimeCost(pathNs: pathNs, missNs: elapsed(from: began, to: reader.nanoseconds()))
            switch (before, after) {
            case let (.read(first), .read(second)):
                return first.sameStart(as: second) ? .read(found, confirmed: true, cost) : .replaced(cost)
            default:
                return .read(found, confirmed: false, cost)
            }
        }
    }

    private static func elapsed(from start: UInt64, to end: UInt64) -> UInt64 {
        end >= start ? end - start : 0
    }
}
