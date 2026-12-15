// SPDX-License-Identifier: Apache-2.0

import Darwin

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
/// insertion in the fixed flow table and one record into the fixed batch. Nothing here allocates after `init`, makes a
/// system call, does I/O or waits, so the lock is never held across a slow call. Off the hot path, the background
/// reader takes it to swap the queue and to cache each answer it confirmed, and the pass once a second to swap the
/// batch.
struct FilterState: Sendable {
    var flows = FlowCounters()
    var reports = ReportCounters()
    private(set) var table: FlowTable
    /// The batch the hot path fills. The identifier swaps it for its spare once a second.
    var batch: FlowBatch
    private(set) var newFlowNs = Log2Histogram()
    /// `handleNewFlow`'s time for the flows where the cache missed a process: queued, and the reader woken, or the
    /// queue full.
    private(set) var newFlowWithMissNs = Log2Histogram()
    private(set) var startReadNs = Log2Histogram()
    /// The flow-time identifier's cache, its queue for the background reader, and their counts.
    var hot: HotIdentifier
    private(set) var calls = NewFlowCallStats()
    private(set) var firstFlow: ClockReading?
    var scenario: Scenario = .none
    private(set) var tableInserted: UInt64 = 0
    private(set) var tableDuplicates: UInt64 = 0
    private(set) var tableFull: UInt64 = 0
    private(set) var tableRemoved: UInt64 = 0
    /// Calls of the data callbacks. The filter asks for no data, so this stays zero.
    var dataCallbacks: UInt64 = 0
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
    /// `uptimeNanoseconds()`.
    mutating func recordNewFlow(_ flow: NewFlow, inFlight: Int = 1, began: UInt64) {
        if firstFlow == nil {
            firstFlow = ClockReading.now()
        }
        countKinds(flow)
        countTokens(flow)
        flows.addresses.add(flow.address)
        flows.ports.add(flow.port)
        flows.names.add(flow.hostname)
        switch table.insert(flow.key, FlowTable.Entry(port: flow.port, transport: flow.transport)) {
        case .inserted: tableInserted &+= 1
        case .duplicate: tableDuplicates &+= 1
        case .full: tableFull &+= 1
        }
        let record = FlowRecord(
            app: flow.appToken.facts,
            process: flow.processToken.facts,
            start: flow.start.flatMap {
                if case let .read(start) = $0 {
                    start
                } else {
                    nil
                }
            },
            direction: flow.direction,
            transport: flow.transport,
            port: flow.port,
            hostname: flow.hostname.shape,
            address: flow.address,
            appClass: hot.note(flow.identity.app),
            processClass: hot.note(flow.identity.process)
        )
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

    private mutating func countKinds(_ flow: NewFlow) {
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

    private mutating func countTokens(_ flow: NewFlow) {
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
        countStart(flow)
    }

    private mutating func countStart(_ flow: NewFlow) {
        switch flow.start {
        case nil:
            break
        case .read:
            flows.startRead &+= 1
            startReadNs.record(flow.startReadNs)
        case let .failed(errno: code):
            startReadNs.record(flow.startReadNs)
            countStartFailure(code)
        }
    }

    private mutating func countStartFailure(_ code: Int32) {
        switch code {
        case ESRCH: flows.startGone &+= 1
        case EPERM: flows.startDenied &+= 1
        default:
            flows.startOtherError &+= 1
            flows.startOtherLastErrno = Int64(code)
        }
    }

    /// Counts a report, and matches a close to the flow the table holds.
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
        guard let entry = table.remove(key) else {
            reports.closedUnmatched &+= 1
            return
        }
        tableRemoved &+= 1
        reports.closedMatched &+= 1
        reports.bytesInByPort.add(entry.port, report.bytesIn)
        reports.bytesOutByPort.add(entry.port, report.bytesOut)
    }

    private mutating func countKinds(_ report: ReportFacts) {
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

    /// Sets every count and histogram back to zero, and empties the batch of flows waiting for the identifier and the
    /// queue of processes waiting for the reader, so that none of them is counted in the next scenario. The flows the
    /// table holds stay, so their closes still match, and so does the flow-time cache.
    mutating func resetCounters() {
        flows = FlowCounters()
        reports = ReportCounters()
        newFlowNs = Log2Histogram()
        newFlowWithMissNs = Log2Histogram()
        startReadNs = Log2Histogram()
        hot.resetCounters()
        calls = NewFlowCallStats()
        tableInserted = 0
        tableDuplicates = 0
        tableFull = 0
        tableRemoved = 0
        dataCallbacks = 0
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
