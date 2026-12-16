// SPDX-License-Identifier: Apache-2.0

/// What the background identifier and the background reader own, behind a lock of their own that the hot path never
/// takes: the caches, the spare batch and spare queue they swap with the hot path's, the counts per bucket, and the
/// names of the `chrome` bucket's programs.
struct IdentificationState {
    private(set) var identifier: Identifier
    /// The batch the identifier works on. Empty between passes; swapped with the hot path's full one.
    var spare: FlowBatch
    /// The background reader (`QueuedReader`).
    var reads: QueuedReader
    private(set) var buckets: [BucketCounters]
    /// The programs of the bucket whose programs are named, and the flows and processes counted under each.
    private(set) var programs = ProgramNames()

    /// `queueCapacity` must be the hot path's (`HotIdentifier`), since the two queues are swapped.
    init(
        batchCapacity: Int = 16384,
        cacheCapacity: Int = 4096,
        queueCapacity: Int = ProcessQueue.filterCapacity
    ) {
        identifier = Identifier(capacity: cacheCapacity)
        spare = FlowBatch(capacity: batchCapacity)
        reads = QueuedReader(queueCapacity: queueCapacity)
        buckets = PathBucket.allCases.map { BucketCounters(bucket: $0) }
    }

    /// Reads every process of the reader's spare queue, then empties it, keeping its slots. A process the background
    /// cache knows, or one already read with no answer, is not read again, and is counted under `notRead`. A confirmed
    /// answer goes into the background cache here, and to `learn`, which caches it for the hot path; for a process of
    /// the bucket whose programs are named, the answer carries its name's place in `programs` first.
    mutating func readQueued(
        into bytes: UnsafeMutableBufferPointer<UInt8>,
        reader: some ProcessReading,
        learn: (TokenFacts, PathClass) -> Void
    ) {
        let entries = reads.spare.filled
        reads.countRun(entries: entries)
        for index in 0 ..< entries {
            let entry = reads.spare.entry(at: index)
            reads.noteTaken(entry, reader: reader)
            if identifier.knows(entry.process) {
                reads.count(.alreadyKnown, name: .notRead)
            } else if reads.hasSettled(entry.process) {
                reads.count(.alreadySettled, name: .notRead)
            } else if case let .identified(found, program) = reads.read(entry, into: bytes, reader: reader) {
                var named = found
                named.program = programs.slot(for: program, in: found.bucket)
                identifier.learn(entry.process, named)
                learn(entry.process, named)
            }
        }
        reads.spare.empty()
    }

    /// Puts every record of the spare batch in a bucket, then empties the batch. Reads no process: a class comes from
    /// the flow-time cache, through the record, or from the background reader's answers, and a process the reader has
    /// no answer for is `notIdentified` (ruling K3).
    mutating func identifySpare() {
        let records = spare.added
        identifier.countPass(records: records.count)
        for record in records {
            count(record)
        }
        spare.empty()
    }

    private mutating func count(_ record: FlowRecord) {
        var flow = CountedFlow(found: PathClass(bucket: .noToken))
        var counted: TokenFacts?
        if let app = record.app {
            flow.found = record.appClass ?? identifier.pathClass(of: app)
            flow.atFlowTime = record.appClass != nil
            counted = app
        } else if let process = record.process {
            flow.found = record.processClass ?? identifier.pathClass(of: process)
            flow.atFlowTime = record.processClass != nil
            counted = process
        }
        if let app = record.app, let process = record.process, app.pid != process.pid {
            flow.via = (record.processClass ?? identifier.pathClass(of: process)).bucket
        }
        if let counted {
            flow.newProcess = identifier.countsAsNew(counted, in: flow.found.bucket)
        }
        buckets[flow.found.bucket.index].add(record, flow)
        if flow.found.bucket == ProgramNames.bucket {
            programs.count(flow.found.program, newProcess: flow.newProcess)
        }
    }

    /// Sets the counts per bucket, the counts under each program name and the reader's counts back to zero, and
    /// forgets which processes were counted. The caches and the program names stay.
    mutating func resetCounters() {
        buckets = PathBucket.allCases.map { BucketCounters(bucket: $0) }
        identifier.resetCounted()
        reads.resetCounters()
        programs.resetCounters()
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
        if record.address == .loopback {
            loopback &+= 1
        }
        ports.add(record.port)
        if record.transport == .udp {
            udpPorts.add(record.port)
        }
        if record.direction == .outbound {
            addOutbound(record)
        }
        bucketAtFlowTime &+= flow.atFlowTime ? 1 : 0
        distinctProcesses &+= flow.newProcess ? 1 : 0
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
