// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The background identifier: once a second, off the hot path, it puts each flow of a batch that the flow-time
/// identifier could not identify in a bucket by the path of the program that made it, and reads the bucket of every
/// flow's parent process. It keeps bounded caches of the buckets of the processes and parents it has read (and of the
/// processes the background reader identified), and a bounded set of the processes it has counted, and never keeps a
/// path.
struct Identifier {
    /// The most processes the cache holds. The oldest entry goes first when it is full.
    let capacity: Int
    private var processes: RingCache<TokenFacts, PathClass>
    private var parents: RingCache<ParentKey, PathBucket>
    /// The processes counted in each bucket's `distinctProcesses` since the last reset; at most `capacity`.
    private var counted: Set<CountedProcess>
    private(set) var stats = IdentifierStats()

    init(capacity: Int = 4096) {
        self.capacity = max(1, capacity)
        processes = RingCache(capacity: self.capacity)
        parents = RingCache(capacity: self.capacity)
        counted = Set(minimumCapacity: self.capacity)
    }

    var cached: Int {
        processes.count
    }

    /// Whether the cache holds a process. Counts nothing.
    func knows(_ process: TokenFacts) -> Bool {
        processes.value(for: process) != nil
    }

    /// Caches a class the background reader confirmed, unless the cache holds the process already, so that the pass
    /// puts the process's flows in their bucket without reading it again.
    mutating func learn(_ process: TokenFacts, _ found: PathClass) {
        guard !knows(process) else {
            return
        }
        if processes.insert(process, found) {
            stats.cacheEvictions &+= 1
        }
    }

    /// The bucket of the process a token names (`pathClass(of:expectedStart:reader:)`).
    mutating func bucket(
        of process: TokenFacts,
        expectedStart: ProcessStart?,
        reader: some ProcessReading
    ) -> PathBucket {
        pathClass(of: process, expectedStart: expectedStart, reader: reader).bucket
    }

    /// The class of the process a token names. `expectedStart` is the start the hot path read for it, if it did: a
    /// process found to have started at another time has taken the pid over, and its path says nothing about the
    /// flow. A cached answer needs no check, since the cache is keyed by pid version as well as pid.
    mutating func pathClass(
        of process: TokenFacts,
        expectedStart: ProcessStart?,
        reader: some ProcessReading
    ) -> PathClass {
        if let known = processes.value(for: process) {
            stats.cacheHits &+= 1
            return known
        }
        stats.cacheMisses &+= 1
        if let expectedStart {
            switch reader.start(of: process.pid) {
            case let .read(now) where now.sameStart(as: expectedStart):
                break
            case .read:
                stats.replacedBeforeIdentified &+= 1
                return PathClass(bucket: .notIdentified)
            case .failed:
                stats.recheckFailed &+= 1
            }
        }
        switch reader.pathBucket(of: process.pid) {
        case let .classified(found):
            stats.pathRead &+= 1
            if processes.insert(process, found) {
                stats.cacheEvictions &+= 1
            }
            return found
        case let .failed(errno: code):
            countPathFailure(code)
            return PathClass(bucket: .notIdentified)
        }
    }

    private mutating func countPathFailure(_ code: Int32) {
        switch code {
        case ESRCH: stats.pathGone &+= 1
        case EPERM: stats.pathDenied &+= 1
        default:
            stats.pathOtherError &+= 1
            stats.pathOtherLastErrno = Int64(code)
        }
    }

    /// The bucket of the parent of a process whose start the hot path read. A parent that started after the child is
    /// not its parent: the child's parent had ended and its pid had been given to a new process.
    mutating func parent(of child: ProcessStart, reader: some ProcessReading) -> ParentRead {
        guard case let .read(parentStart) = reader.start(of: child.parent) else {
            stats.parentFailed &+= 1
            return .failed
        }
        if parentStart.started(after: child) {
            return .replaced
        }
        let key = ParentKey(
            pid: child.parent, seconds: parentStart.seconds, microseconds: parentStart.microseconds
        )
        if let known = parents.value(for: key) {
            stats.parentCacheHits &+= 1
            return .bucket(known)
        }
        switch reader.pathBucket(of: child.parent) {
        case let .classified(found):
            stats.parentPathRead &+= 1
            _ = parents.insert(key, found.bucket)
            return .bucket(found.bucket)
        case .failed:
            stats.parentFailed &+= 1
            return .failed
        }
    }

    /// Whether a process is counted in a bucket for the first time since the last reset. When the set of counted
    /// processes is full, a new one is not counted, and that is counted.
    mutating func countsAsNew(_ process: TokenFacts, in bucket: PathBucket) -> Bool {
        let entry = CountedProcess(bucket: bucket, process: process)
        if counted.contains(entry) {
            return false
        }
        guard counted.count < capacity else {
            stats.distinctNotCounted &+= 1
            return false
        }
        counted.insert(entry)
        return true
    }

    /// Forgets which processes were counted, so that the next scenario counts its own. The caches stay.
    mutating func resetCounted() {
        counted.removeAll(keepingCapacity: true)
    }

    /// Notes one pass over a batch.
    mutating func countPass(records: Int) {
        stats.passes &+= 1
        stats.records &+= UInt64(records)
        stats.largestBatch = max(stats.largestBatch, UInt64(records))
    }
}

/// What reading a flow's parent process gave.
enum ParentRead: Sendable, Equatable {
    case bucket(PathBucket)
    /// The process now at the parent's pid started after the child.
    case replaced
    /// Its start or its path could not be read.
    case failed
}

/// A parent process: its pid and its start, since the background pass has no pid version for it.
struct ParentKey: Sendable, Hashable {
    var pid: Int32
    var seconds: UInt64
    var microseconds: UInt64
}

/// A process counted in a bucket.
struct CountedProcess: Sendable, Hashable {
    var bucket: PathBucket
    var process: TokenFacts
}

/// A cache of fixed capacity for the background pass: when it is full, the entry put in longest ago goes first.
struct RingCache<Key: Hashable, Value> {
    let capacity: Int
    private var values: [Key: Value]
    private var order: [Key?]
    private var next = 0

    init(capacity: Int) {
        self.capacity = max(1, capacity)
        values = Dictionary(minimumCapacity: self.capacity)
        order = Array(repeating: nil, count: self.capacity)
    }

    var count: Int {
        values.count
    }

    func value(for key: Key) -> Value? {
        values[key]
    }

    /// Adds an entry that is not in the cache, and answers whether the oldest went to make room.
    mutating func insert(_ key: Key, _ value: Value) -> Bool {
        var evicted = false
        if let oldest = order[next] {
            values[oldest] = nil
            evicted = true
        }
        order[next] = key
        values[key] = value
        next = (next + 1) % capacity
        return evicted
    }
}
