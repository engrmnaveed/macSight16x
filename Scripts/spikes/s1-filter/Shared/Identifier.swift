// SPDX-License-Identifier: Apache-2.0

/// The background identifier: once a second, off the hot path, it puts each flow of a batch that the flow-time
/// identifier did not identify in a bucket, from the background reader's answers. It keeps a bounded cache of the
/// buckets of the processes the reader identified, and a bounded set of the processes it has counted. It reads no
/// process and never keeps a path.
struct Identifier {
    /// The most processes the cache holds. The oldest entry goes first when it is full.
    let capacity: Int
    private var processes: RingCache<TokenFacts, PathClass>
    /// The processes counted in each bucket's `distinctProcesses` since the last reset; at most `capacity`.
    private var counted: Set<CountedProcess>
    private(set) var stats = IdentifierStats()

    init(capacity: Int = 4096) {
        self.capacity = max(1, capacity)
        processes = RingCache(capacity: self.capacity)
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
    /// puts the process's flows in their bucket.
    mutating func learn(_ process: TokenFacts, _ found: PathClass) {
        guard !knows(process) else {
            return
        }
        if processes.insert(process, found) {
            stats.cacheEvictions &+= 1
        }
    }

    /// The class the background reader confirmed for a process, or `notIdentified` when it has none: the process had
    /// gone, changed hands, could not be confirmed or read, or was never queued. Reads nothing.
    mutating func pathClass(of process: TokenFacts) -> PathClass {
        if let known = processes.value(for: process) {
            stats.cacheHits &+= 1
            return known
        }
        stats.cacheMisses &+= 1
        return PathClass(bucket: .notIdentified)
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

    /// Forgets which processes were counted, so that the next scenario counts its own. The cache stays.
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
