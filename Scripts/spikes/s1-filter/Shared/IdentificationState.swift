// SPDX-License-Identifier: Apache-2.0

/// What the background identifier owns, behind a lock of its own that the hot path never takes: the caches, the spare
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

    /// Puts every record of the spare batch in a bucket, then empties the batch. A process the flow-time identifier
    /// gave a class is not read again; the parent of every flow whose start was read is.
    mutating func identifySpare(reader: some ProcessReading) {
        let records = spare.added
        identifier.countPass(records: records.count)
        for record in records {
            count(record, reader: reader)
        }
        spare.empty()
    }

    private mutating func count(_ record: FlowRecord, reader: some ProcessReading) {
        var flow = CountedFlow(found: PathClass(bucket: .noToken))
        var counted: TokenFacts?
        if let app = record.app {
            flow.found = record.appClass ?? identifier.pathClass(of: app, expectedStart: record.start, reader: reader)
            flow.atFlowTime = record.appClass != nil
            counted = app
            flow.parent = record.start.map { identifier.parent(of: $0, reader: reader) }
        } else if let process = record.process {
            flow.found = record.processClass ?? identifier.pathClass(of: process, expectedStart: nil, reader: reader)
            flow.atFlowTime = record.processClass != nil
            counted = process
        }
        if let app = record.app, let process = record.process, app.pid != process.pid {
            flow.via = record.processClass?.bucket
                ?? identifier.bucket(of: process, expectedStart: nil, reader: reader)
        }
        if let counted {
            flow.newProcess = identifier.countsAsNew(counted, in: flow.found.bucket)
        }
        buckets[flow.found.bucket.index].add(record, flow)
    }

    /// Sets the counts per bucket back to zero, and forgets which processes were counted. The caches stay.
    mutating func resetCounters() {
        buckets = PathBucket.allCases.map { BucketCounters(bucket: $0) }
        identifier.resetCounted()
    }
}

/// What the background pass learned about one flow, beyond its record.
struct CountedFlow {
    /// The class of the flow's process: the app's, or the process's when there was no app token.
    var found: PathClass
    /// The class came from the flow-time identifier.
    var atFlowTime = false
    /// The bucket of the process that made the flow, when that was not the app.
    var via: PathBucket?
    /// The flow's parent, when the app's start was read at flow time.
    var parent: ParentRead?
    /// The flow's process is counted in its bucket for the first time since the last reset.
    var newProcess = false
}

extension BucketCounters {
    /// Counts one flow.
    mutating func add(_ record: FlowRecord, _ flow: CountedFlow) {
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
        if let via = flow.via {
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
        bucketAtFlowTime &+= flow.atFlowTime ? 1 : 0
        distinctProcesses &+= flow.newProcess ? 1 : 0
        addParent(flow.parent)
        addShapes(flow.found.shapes)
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

    private mutating func addParent(_ parent: ParentRead?) {
        switch parent {
        case nil:
            parentUnknown &+= 1
        case let .bucket(bucket)?:
            parentBucket[bucket.index] &+= 1
        case .replaced?:
            parentReplaced &+= 1
            parentBucket[PathBucket.notIdentified.index] &+= 1
        case .failed?:
            parentBucket[PathBucket.notIdentified.index] &+= 1
        }
    }

    private mutating func addShapes(_ shapes: PathShapes) {
        guard shapes.underSystem else {
            return
        }
        systemPath &+= 1
        systemPathWithWebKitFramework &+= shapes.webKitFramework ? 1 : 0
        systemPathWithCryptexes &+= shapes.cryptexes ? 1 : 0
        systemPathWithWebKitProcessName &+= shapes.webKitProcessName ? 1 : 0
    }
}
