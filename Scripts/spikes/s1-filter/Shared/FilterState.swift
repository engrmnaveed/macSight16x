// SPDX-License-Identifier: Apache-2.0

/// A report from the system about a flow, as numbers and cases.
struct ReportFacts: Sendable, Equatable {
    enum Event: Sendable, Equatable {
        case newFlow, dataDecision, flowClosed, statistics, other
    }

    enum Action: Sendable, Equatable {
        case allow, filterData, other
    }

    var event: Event
    var action: Action
    var key: FlowKey?
    var bytesIn: UInt64
    var bytesOut: UInt64

    init(event: Event, action: Action, key: FlowKey?, bytesIn: UInt64, bytesOut: UInt64) {
        self.event = event
        self.action = action
        self.key = key
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }

    /// A report as the system gives it, with byte counts that are signed numbers. A negative count is zero: the
    /// filter never traps on a number the system hands it.
    init(event: Event, action: Action, key: FlowKey?, inboundByteCount: Int, outboundByteCount: Int) {
        self.init(
            event: event, action: action, key: key,
            bytesIn: UInt64(clamping: inboundByteCount), bytesOut: UInt64(clamping: outboundByteCount)
        )
    }
}

/// Everything the hot path writes, behind the filter's `state` lock.
///
/// `handleNewFlow` takes the lock twice: once to look the flow's processes up in the flow-time cache and queue those it
/// does not know (`FlowTimeIdentification`), and once for `recordNewFlow`: counts and histograms held inline, one
/// insertion in the fixed flow table, one record into the fixed batch and, for a flow to the lab's port, one row of a
/// fixed table. A data callback takes it once, in a data mode (`recordData`): one lookup in the table, and counts; for
/// the first outbound chunk of a flow the first-bytes mode watched, a copy of its first five bytes (`ChunkHead`) and
/// the reading of three of them (`FirstChunk`). A close report takes it once: counts, one removal from the table and,
/// for a flow to the lab's port, one row found among at most 32. Nothing here allocates after `init`, makes a system
/// call, does I/O or waits. Off the hot path, the background reader takes it to swap the queue and to cache each answer
/// it confirmed, the pass once a second to swap the batch and the queue, and a snapshot to copy its fixed fields
/// (`HotCounts`), which allocates nothing: the snapshot's arrays (of the histograms, the counts by bucket, the
/// first-bytes and DNS records, the lab's rows) are built from that copy after the lock is let go
/// (`FilterSnapshot.fill`).
struct FilterState: Sendable {
    var flows = FlowCounters()
    var reports = ReportCounters()
    private(set) var table: FlowTable
    /// The batch the hot path fills. The identifier swaps it for its spare once a second.
    var batch: FlowBatch
    private(set) var newFlowNs = Log2Histogram()
    /// `handleNewFlow`'s time for the flows where the cache missed a process: queued, or the queue full.
    private(set) var newFlowWithMissNs = Log2Histogram()
    /// The flow-time identifier's cache, its queue for the background reader, and their counts.
    var hot: HotIdentifier
    private(set) var calls = NewFlowCallStats()
    private(set) var firstFlow: ClockReading?
    var scenario: Scenario = .none
    private(set) var tableInserted: UInt64 = 0
    private(set) var tableDuplicates: UInt64 = 0
    private(set) var tableFull: UInt64 = 0
    private(set) var tableRemoved: UInt64 = 0
    /// Calls of the four data callbacks, all together. They are called only for the flows a data mode watched, so this
    /// stays zero while no data mode has been set. After a mode ends, a flow it watched is still called at the next
    /// chunk of each direction it watched: the mode in force then answers that chunk (`ModeInForce.step`).
    private(set) var dataCallbacks: UInt64 = 0
    /// The data callbacks' counts (`recordData`), the bytes they were shown by the flow's bucket at flow time, and
    /// their time.
    private(set) var data = DataCallbackStats()
    private(set) var dataInboundByBucket = BucketTotals()
    private(set) var dataOutboundByBucket = BucketTotals()
    private(set) var dataCallbackNs = Log2Histogram()
    /// The first-bytes mode's counts, by the flow's bucket at flow time (piece E2).
    private(set) var firstChunks = FirstChunkTotals()
    /// The inbound chunks and bytes of the flows to port 53 and 853, by the flow's bucket at flow time (ruling D5).
    private(set) var dnsInbound = DNSInboundTotals()
    /// The flows to the lab's port, one row each (piece E2).
    private(set) var labRows = LabRows()
    private(set) var counterResets: UInt64 = 0

    /// `queueCapacity` must be the background reader's (`IdentificationState`), since the two queues are swapped.
    init(
        tableBits: Int = 16,
        batchCapacity: Int = 16384,
        cacheBits: Int = 12,
        queueCapacity: Int = ProcessQueue.filterCapacity
    ) {
        table = FlowTable(bits: tableBits)
        batch = FlowBatch(capacity: batchCapacity)
        hot = HotIdentifier(cacheBits: cacheBits, queueCapacity: queueCapacity)
    }

    /// Counts a new flow and what the flow-time identifier made of it. `inFlight` is how many calls of `handleNewFlow`
    /// were running when this one began, itself counted (`NewFlowCalls`); `began` is when it started, on
    /// `uptimeNanoseconds()`; `watched` is the plan its verdict watches its data with (`WatchVerdict.watchData`), or
    /// `nil` when it was allowed outright.
    mutating func recordNewFlow(_ flow: NewFlow, inFlight: Int = 1, began: UInt64, watched: PeekPlan? = nil) {
        if firstFlow == nil {
            firstFlow = ClockReading.now()
        }
        countKinds(flow)
        countTokens(flow)
        flows.addresses.add(flow.address)
        flows.ports.add(flow.port)
        flows.names.add(flow.hostname)
        data.newFlowsWatched &+= watched != nil ? 1 : 0
        labRows.add(flow)
        let record = FlowRecord(
            app: flow.appToken.facts,
            process: flow.processToken.facts,
            direction: flow.direction,
            transport: flow.transport,
            port: flow.port,
            hostname: flow.hostname.shape,
            address: flow.address,
            appClass: hot.note(flow.identity.app),
            processClass: hot.note(flow.identity.process)
        )
        let bucket = Self.bucketAtFlowTime(record)
        let firstChunkOnly = watched?.firstChunkOnly == true
        if firstChunkOnly {
            firstChunks.noteWatched(bucket)
        }
        let entry = FlowTable.Entry(
            port: flow.port, transport: flow.transport, bucket: bucket, firstChunk: firstChunkOnly
        )
        switch table.insert(flow.key, entry) {
        case .inserted: tableInserted &+= 1
        case .duplicate: tableDuplicates &+= 1
        case .full: tableFull &+= 1
        }
        if !batch.add(record) {
            flows.batchFull &+= 1
        }
        let running = UInt64(clamping: inFlight)
        calls.peakInFlight = max(calls.peakInFlight, running)
        calls.overlapping &+= running > 1 ? 1 : 0
        let now = uptimeNanoseconds()
        let took = now >= began ? now - began : 0
        newFlowNs.record(took)
        if flow.identity.missed {
            newFlowWithMissNs.record(took)
        }
    }

    /// The bucket the flow-time cache gave a flow, chosen as the pass once a second chooses it
    /// (`IdentificationState`): the app token's process, or the process token's when the flow had no app token;
    /// `noToken` when it had neither; `nil` when the cache did not know the process then.
    static func bucketAtFlowTime(_ record: FlowRecord) -> PathBucket? {
        if record.app != nil {
            return record.appClass?.bucket
        }
        if record.process != nil {
            return record.processClass?.bucket
        }
        return .noToken
    }

    /// Counts a call of a data callback and gives its answer in the mode in force (`mode`). `shown` is the length of
    /// the chunk the system showed, zero for the complete callbacks. The flow's port class, transport and bucket at
    /// flow time come from the table; a flow the table does not hold has its chunk counted in the totals alone, and the
    /// rest of it allowed. `began` is when the callback began, on `uptimeNanoseconds()`.
    ///
    /// `firstBytes` reads the chunk (`DataCallbacks.record` gives it: the chunk's head, then `FirstChunk.of`). It is
    /// called at most once, and only for the first outbound chunk of a flow the first-bytes mode watched, which is then
    /// counted and answered by allowing the rest of the flow. For any other chunk, a DNS flow's included, no byte is
    /// read: only its length is counted.
    ///
    /// Bounded work: one lookup in the table, counts and the histograms, and at most the copy of five bytes and the
    /// reading of three. Nothing allocates.
    mutating func recordData( // swiftlint:disable:this function_parameter_count
        _ callback: DataCallback,
        key: FlowKey,
        shown: Int,
        mode: ModeInForce,
        began: UInt64,
        firstBytes: () -> FirstChunk
    ) -> DataStep {
        dataCallbacks &+= 1
        let step: DataStep
        switch callback {
        case .inbound:
            data.inboundCalls &+= 1
            step = countChunk(.inbound, key: key, shown: shown, mode: mode, firstBytes: firstBytes)
        case .outbound:
            data.outboundCalls &+= 1
            step = countChunk(.outbound, key: key, shown: shown, mode: mode, firstBytes: firstBytes)
        case .inboundComplete:
            data.inboundCompleteCalls &+= 1
            step = .allowRest
        case .outboundComplete:
            data.outboundCompleteCalls &+= 1
            step = .allowRest
        }
        switch step {
        case .passAll: data.passedAll &+= 1
        case .allowRest: data.allowedRest &+= 1
        }
        let now = uptimeNanoseconds()
        dataCallbackNs.record(now >= began ? now - began : 0)
        return step
    }

    /// Counts a chunk by its length, and gives its answer: for the first outbound chunk of a flow watched for it, the
    /// chunk's facts counted (`firstBytes`, its one call) and the rest of the flow allowed; for any other, the mode's.
    private mutating func countChunk(
        _ direction: DataDirection, key: FlowKey, shown: Int, mode: ModeInForce, firstBytes: () -> FirstChunk
    ) -> DataStep {
        let bytes = UInt64(clamping: shown)
        data.largestChunk = max(data.largestChunk, bytes)
        let entry = table.entry(for: key, takingFirstChunk: direction == .outbound)
        data.flowNotHeld &+= entry == nil ? 1 : 0
        switch direction {
        case .inbound:
            data.inboundBytes &+= bytes
            if let entry {
                data.inboundBytesByPort.add(entry.port, bytes)
                dataInboundByBucket.add(entry.bucket, bytes)
                dnsInbound.add(port: entry.port, bucket: entry.bucket, bytes: bytes)
            }
        case .outbound:
            data.outboundBytes &+= bytes
            if let entry {
                data.outboundBytesByPort.add(entry.port, bytes)
                dataOutboundByBucket.add(entry.bucket, bytes)
            }
        }
        if direction == .outbound, let entry, entry.firstChunk {
            firstChunks.add(firstBytes(), bucket: entry.bucket)
            return .allowRest
        }
        return mode.step(direction, port: entry?.port, transport: entry?.transport)
    }

    /// Counts a report, and matches a close to the flow the table holds, and to its row when it is a flow to the lab's
    /// port (or a flow the table does not hold, while there are rows: a lab flow that found the table full).
    mutating func recordReport(_ report: ReportFacts) {
        countKinds(report)
        guard let key = report.key else {
            reports.withoutFlow &+= 1
            return
        }
        guard report.event == .flowClosed else {
            return
        }
        if report.bytesIn > 0 || report.bytesOut > 0 {
            reports.closedWithBytes &+= 1
        } else {
            reports.closedWithoutBytes &+= 1
        }
        reports.bytesIn &+= report.bytesIn
        reports.bytesOut &+= report.bytesOut
        let held = table.remove(key)
        if held?.port == .lab || (held == nil && labRows.used > 0) {
            _ = labRows.close(key, bytesIn: report.bytesIn, bytesOut: report.bytesOut)
        }
        guard let entry = held else {
            reports.closedUnmatched &+= 1
            return
        }
        tableRemoved &+= 1
        reports.closedMatched &+= 1
        reports.bytesInByPort.add(entry.port, report.bytesIn)
        reports.bytesOutByPort.add(entry.port, report.bytesOut)
    }

    /// Sets every count and histogram back to zero, and empties the batch of flows waiting for the identifier, the
    /// queue of processes waiting for the reader and the lab's rows, so that none of them is counted in the next
    /// scenario. The flows the table holds stay, so their closes still match, and so do the flow-time cache and each
    /// flow's first-chunk mark.
    mutating func resetCounters() {
        flows = FlowCounters()
        reports = ReportCounters()
        newFlowNs = Log2Histogram()
        newFlowWithMissNs = Log2Histogram()
        hot.resetCounters()
        calls = NewFlowCallStats()
        tableInserted = 0
        tableDuplicates = 0
        tableFull = 0
        tableRemoved = 0
        dataCallbacks = 0
        data = DataCallbackStats()
        dataInboundByBucket = BucketTotals()
        dataOutboundByBucket = BucketTotals()
        dataCallbackNs = Log2Histogram()
        firstChunks = FirstChunkTotals()
        dnsInbound = DNSInboundTotals()
        labRows.empty()
        batch.empty()
        counterResets &+= 1
    }

    /// The table's numbers now.
    var tableStats: TableStats {
        TableStats(
            capacity: UInt64(table.capacity),
            entries: UInt64(table.held),
            inserted: tableInserted,
            duplicates: tableDuplicates,
            full: tableFull,
            removed: tableRemoved,
            longestProbe: UInt64(table.longestProbe)
        )
    }
}

/// The counts by kind of a new flow and of a report, outside the type's body so that it stays within the lint's length.
private extension FilterState {
    mutating func countKinds(_ flow: NewFlow) {
        flows.flows &+= 1
        if flow.isSocket {
            flows.socketFlows &+= 1
        } else {
            flows.otherFlows &+= 1
        }
        switch flow.direction {
        case .outbound: flows.outbound &+= 1
        case .inbound: flows.inbound &+= 1
        case .other: flows.directionOther &+= 1
        }
        switch flow.family {
        case .ipv4: flows.ipv4 &+= 1
        case .ipv6: flows.ipv6 &+= 1
        case .other: flows.familyOther &+= 1
        }
        switch flow.transport {
        case .tcp: flows.tcp &+= 1
        case .udp: flows.udp &+= 1
        case .other: flows.transportOther &+= 1
        }
    }

    mutating func countTokens(_ flow: NewFlow) {
        switch flow.appToken {
        case .absent: flows.appTokenAbsent &+= 1
        case .malformed: flows.appTokenMalformed &+= 1
        case .present: flows.appToken &+= 1
        }
        switch flow.processToken {
        case .absent: flows.processTokenAbsent &+= 1
        case .malformed: flows.processTokenMalformed &+= 1
        case .present: flows.processToken &+= 1
        }
        if let app = flow.appToken.facts, let process = flow.processToken.facts {
            if app.pid != process.pid {
                flows.pidsDiffer &+= 1
            } else if app.pidVersion != process.pidVersion {
                flows.samePidOtherVersion &+= 1
            }
        }
    }

    mutating func countKinds(_ report: ReportFacts) {
        switch report.event {
        case .newFlow: reports.newFlow &+= 1
        case .dataDecision: reports.dataDecision &+= 1
        case .flowClosed: reports.flowClosed &+= 1
        case .statistics: reports.statistics &+= 1
        case .other: reports.otherEvent &+= 1
        }
        switch report.action {
        case .allow: reports.actionAllow &+= 1
        case .filterData: reports.actionFilterData &+= 1
        case .other: reports.actionOther &+= 1
        }
    }
}
