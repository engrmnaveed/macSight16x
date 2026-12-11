// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The background identifier: once a second, off the hot path, it puts each flow of a batch in a bucket by the path
/// of the program that made it. It keeps a bounded cache of the buckets of the processes it has read, keyed by pid
/// and pid version, and never keeps a path.
struct Identifier {
    /// The most processes the cache holds. The oldest entry goes first when it is full.
    let capacity: Int
    private var buckets: [TokenFacts: PathBucket]
    private var order: [TokenFacts?]
    private var next = 0
    private(set) var stats = IdentifierStats()

    init(capacity: Int = 4096) {
        self.capacity = max(1, capacity)
        buckets = Dictionary(minimumCapacity: self.capacity)
        order = Array(repeating: nil, count: self.capacity)
    }

    var cached: Int {
        buckets.count
    }

    /// The bucket of the process a token names. `expectedStart` is the start the hot path read for it, if it did: a
    /// process found to have started at another time has taken the pid over, and its path says nothing about the
    /// flow. A cached answer needs no check, since the cache is keyed by pid version as well as pid.
    mutating func bucket(
        of process: TokenFacts,
        expectedStart: ProcessStart?,
        reader: some ProcessReading
    ) -> PathBucket {
        if let known = buckets[process] {
            stats.cacheHits &+= 1
            return known
        }
        stats.cacheMisses &+= 1
        if let expectedStart {
            switch reader.start(of: process.pid) {
            case let .read(now) where now == expectedStart:
                break
            case .read:
                stats.replacedBeforeIdentified &+= 1
                return .notIdentified
            case .failed:
                stats.recheckFailed &+= 1
            }
        }
        switch reader.pathBucket(of: process.pid) {
        case let .bucket(bucket):
            stats.pathRead &+= 1
            remember(process, bucket)
            return bucket
        case let .failed(errno: code):
            countPathFailure(code)
            return .notIdentified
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

    private mutating func remember(_ process: TokenFacts, _ bucket: PathBucket) {
        if let oldest = order[next] {
            buckets[oldest] = nil
            stats.cacheEvictions &+= 1
        }
        order[next] = process
        buckets[process] = bucket
        next = (next + 1) % capacity
    }

    /// Notes one pass over a batch.
    mutating func countPass(records: Int) {
        stats.passes &+= 1
        stats.records &+= UInt64(records)
        stats.largestBatch = max(stats.largestBatch, UInt64(records))
    }
}
