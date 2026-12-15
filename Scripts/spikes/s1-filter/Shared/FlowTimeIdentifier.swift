// SPDX-License-Identifier: Apache-2.0

import Synchronization

// Identification at flow time (finding F1 of session 1; ruling D7: always on; the lead's ruling G1 to G7 after the
// review of piece D). A process that makes one connection and ends, as curl does, is gone before a pass once a second
// can read it. So `handleNewFlow` looks the flow's processes up in a fixed cache, and hands one it does not find, at
// once, to a background reader that reads its path off the hot path (QueuedReader.swift).
//
// The path is never read in `handleNewFlow`. `proc_pidpath` builds the path and then looks it up again in the file
// system (Apple's published kernel source, `proc_pidpathinfo_internal`), so a read can wait on a slow, network or
// user-space volume, and hard rule 3 allows no I/O in `handleNewFlow`. At flow time the filter makes only the one
// `proc_pidinfo` start read that part 1 made (`FlowReading`), looks the processes up under the `state` lock and, on a
// miss, puts the process in a fixed queue with the class of the short name that start read returned (`ShortName`),
// then wakes the reader outside the lock (`ReaderWake`). Nothing else it does leaves the process.
//
// What it keeps: the bucket and four shape Booleans per process, keyed by pid and pid version, in memory only. No
// path, name, pid or token goes into a report, a log line or anything sent: only counts, cases and histograms leave the
// filter (ReportSchema.swift).

/// What the flow-time identifier made of one of a flow's processes.
enum FlowTimeResult: Sendable, Equatable {
    /// The cache knew the process.
    case cached(PathClass)
    /// The cache did not: the process was put in the queue, and the reader woken. The flow's record carries no class,
    /// and the pass once a second puts it in a bucket, by then from the reader's answer if it found one.
    case queued
    /// The cache did not, and the queue was full: the process is left to the pass once a second.
    case queueFull

    /// Whether the cache knew the process.
    var isCached: Bool {
        if case .cached = self {
            return true
        }
        return false
    }
}

/// What the flow-time identifier made of a flow's processes. Small values only.
struct FlowIdentity: Sendable, Equatable {
    /// The app token's process, when the flow had an app token.
    var app: FlowTimeResult?
    /// The process token's process, when the flow had a process token and it named another pid than the app token's.
    var process: FlowTimeResult?

    /// Whether a process was put in the queue, so that the reader is to be woken.
    var queuedAny: Bool {
        app == .queued || process == .queued
    }

    /// Whether the cache missed a process of the flow.
    var missed: Bool {
        app.map { !$0.isCached } == true || process.map { !$0.isCached } == true
    }
}

/// What the flow-time identifier keeps, inside `FilterState`, behind the filter's `state` lock: the cache, the queue
/// for the background reader, and their counts. Every method does bounded work, allocates nothing and makes no system
/// call.
struct HotIdentifier: Sendable {
    private(set) var cache: ProcessCache
    private var queue: ProcessQueue
    private var stats = FlowTimeStats()

    init(cacheBits: Int = 12, queueCapacity: Int = ProcessQueue.filterCapacity) {
        cache = ProcessCache(bits: cacheBits)
        queue = ProcessQueue(capacity: queueCapacity)
    }

    /// The class cached for a process, or, on a miss, the process put in the queue for the reader. Called in
    /// `handleNewFlow`: at most `probeLimit + 1` slots of the cache and one slot of the queue. Counts nothing: `note`
    /// counts the result.
    mutating func look(
        up process: TokenFacts,
        start: ProcessRead?,
        name: ShortName,
        at time: UInt64
    ) -> FlowTimeResult {
        if let found = cache.value(for: process) {
            return .cached(found)
        }
        let entry = QueuedProcess(process: process, startAtFlowTime: start, name: name, queuedAt: time)
        return queue.add(entry) ? .queued : .queueFull
    }

    /// Counts what identifying a process gave, and gives the class the flow's record carries: `nil` when nothing was
    /// asked or the answer is left to the background.
    mutating func note(_ result: FlowTimeResult?) -> PathClass? {
        switch result {
        case nil:
            return nil
        case let .cached(found)?:
            stats.hits &+= 1
            return found
        case .queued?:
            stats.misses &+= 1
            stats.queued &+= 1
            return nil
        case .queueFull?:
            stats.misses &+= 1
            stats.queueFull &+= 1
            return nil
        }
    }

    /// Hands the queue to the reader for its empty one, which the hot path fills next.
    mutating func takeQueue(into spare: inout ProcessQueue) {
        swap(&queue, &spare)
    }

    /// Caches a class the reader confirmed, so that the process's next flow is answered at flow time. Called off the
    /// hot path, under the `state` lock: one insertion, at most `probeLimit + 1` slots.
    mutating func learn(_ process: TokenFacts, _ found: PathClass) {
        switch cache.insert(process, found) {
        case .inserted:
            stats.learned &+= 1
        case .replacedOldest:
            stats.learned &+= 1
            stats.evictions &+= 1
        case .present:
            break
        }
    }

    /// Sets the counts back to zero and empties the queue, so that no process of the last scenario is read and counted
    /// in the next. The cache stays.
    mutating func resetCounters() {
        stats = FlowTimeStats()
        queue.empty()
    }

    /// The counts as a report holds them, with the cache's and the queue's sizes now.
    var report: FlowTimeStats {
        var report = stats
        report.capacity = UInt64(cache.capacity)
        report.entries = UInt64(cache.held)
        report.queueCapacity = UInt64(queue.capacity)
        return report
    }
}

/// The flow-time identifier's step in `handleNewFlow`.
enum FlowTimeIdentification {
    /// Identifies the processes of a flow from the cache: the app token's, and the process token's when it names
    /// another pid. `began` is when `handleNewFlow` began, on `uptimeNanoseconds()`.
    ///
    /// Takes the `state` lock once, to look both processes up and put each one the cache does not know in the queue,
    /// and lets it go. Then, if it queued one, wakes the reader, holding no lock. It reads no process: it is given no
    /// reader to read with. What it found is counted under the `state` lock with the rest of the flow
    /// (`FilterState.recordNewFlow`).
    static func identify(
        _ flow: NewFlow,
        began: UInt64,
        state: borrowing Mutex<FilterState>,
        wake: some ReaderWaking
    ) -> FlowIdentity {
        let app = flow.appToken.facts
        let process = flow.processToken.facts.flatMap { process in
            process.pid == app?.pid ? nil : process
        }
        guard app != nil || process != nil else {
            return FlowIdentity()
        }
        let identity = state.withLock { state in
            FlowIdentity(
                app: app.map { state.hot.look(up: $0, start: flow.start, name: flow.appName, at: began) },
                process: process.map { state.hot.look(up: $0, start: nil, name: .notRead, at: began) }
            )
        }
        if identity.queuedAny {
            wake.wake()
        }
        return identity
    }
}
