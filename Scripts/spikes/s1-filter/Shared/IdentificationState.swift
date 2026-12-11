// SPDX-License-Identifier: Apache-2.0

/// What the background identifier owns, behind a lock of its own that the hot path never takes: the cache, the spare
/// batch it swaps with the hot path's, and the counts per bucket.
struct IdentificationState {
    private(set) var identifier: Identifier
    /// The batch the identifier works on. Empty between passes; swapped with the hot path's full one.
    var spare: FlowBatch
    private(set) var buckets: [BucketCounters]

    init(batchCapacity: Int = 16384, cacheCapacity: Int = 4096) {
        identifier = Identifier(capacity: cacheCapacity)
        spare = FlowBatch(capacity: batchCapacity)
        buckets = PathBucket.allCases.map { BucketCounters(bucket: $0) }
    }

    /// Puts every record of the spare batch in a bucket, then empties the batch.
    mutating func identifySpare(reader: some ProcessReading) {
        let records = spare.added
        identifier.countPass(records: records.count)
        for record in records {
            let made: PathBucket = if let app = record.app {
                identifier.bucket(of: app, expectedStart: record.start, reader: reader)
            } else if let process = record.process {
                identifier.bucket(of: process, expectedStart: nil, reader: reader)
            } else {
                .noToken
            }
            var via: PathBucket?
            if let app = record.app, let process = record.process, app.pid != process.pid {
                via = identifier.bucket(of: process, expectedStart: nil, reader: reader)
            }
            buckets[made.index].add(record, via: via)
        }
        spare.empty()
    }

    /// Sets the counts per bucket back to zero. The cache stays.
    mutating func resetCounters() {
        buckets = PathBucket.allCases.map { BucketCounters(bucket: $0) }
    }
}

extension BucketCounters {
    /// Counts one flow. `via` is the bucket of the process that made it, when that was not the app.
    mutating func add(_ record: FlowRecord, via: PathBucket?) {
        flows &+= 1
        switch record.direction {
        case .outbound: outbound &+= 1
        case .inbound: inbound &+= 1
        case .other: break
        }
        if record.app != nil {
            appToken &+= 1
        }
        if record.process != nil {
            processToken &+= 1
        }
        if let via {
            pidsDiffer &+= 1
            viaProcessBucket[via.index] &+= 1
        }
        if record.start != nil {
            startRead &+= 1
        }
        if record.address == .loopback {
            loopback &+= 1
        }
        ports.add(record.port)
        if record.direction == .outbound {
            addOutbound(record)
        }
    }

    /// Counts an outbound flow by its transport and whether it had a name (question 8).
    private mutating func addOutbound(_ record: FlowRecord) {
        let named = record.hostname == .name
        switch record.transport {
        case .tcp:
            outboundTCP &+= 1
            outboundTCPWithName &+= named ? 1 : 0
        case .udp:
            outboundUDP &+= 1
            outboundUDPWithName &+= named ? 1 : 0
        case .other:
            break
        }
        if record.hostname == .ipLiteral {
            outboundWithIPLiteral &+= 1
        }
    }
}
