// SPDX-License-Identifier: Apache-2.0

/// How the filter's settings went, at start or when the host last asked for them again.
enum SettingsOutcome: String, ReportEnum {
    case notApplied
    /// The loopback rules and the default action were applied, at start or again at the host's request.
    case loopbackRules
    /// The loopback rules were refused at start, so the system's default settings stayed: every flow but loopback.
    case rulesRefused
    /// The default action alone was applied again, at the host's request: loopback flows are left to the system.
    case withoutLoopbackRules
    /// Settings the host asked for were refused; which settings stand then is not known (**Verify**).
    case changeRefused
}

/// Whether the filter's XPC listener checks who connects.
enum PeerCheck: String, ReportEnum {
    /// Listening, and only for a peer that meets the requirement made from this build's own team.
    case required
    /// Not listening: this build's signature has no team, so no requirement can be made (an unsigned build).
    case noTeam
    /// Not listening: the Mach service name in the extension's Info.plist is not the group's name and `.filter`.
    case unexpectedServiceName
}

/// Everything the filter reports, at one moment. Numbers and fixed cases (`ReportRecord`), and from format 4 one kind
/// of observed text: the `chrome` bucket's program names, in `chromePrograms`, within their limits (`ObservedName`).
struct FilterSnapshot: ReportRecord {
    var format = ReportFormat.version
    var osVersion = OSVersionRecord()
    var build: BuildStamp?
    var taken = ClockReading()
    var extensionStarted = ClockReading()
    var firstFlow: ClockReading?
    var scenario = Scenario.none
    var settings = SettingsOutcome.notApplied
    /// The error code of the refused settings, zero when none was refused.
    var settingsErrorCode: Int64 = 0
    /// Times the host asked for the settings again (`setLoopbackRules`) and the system answered.
    var settingsChanges: UInt64 = 0
    var peerCheck = PeerCheck.noTeam
    var connectionsAccepted: UInt64 = 0
    var flows = FlowCounters()
    var reports = ReportCounters()
    var table = TableStats()
    var batchCapacity: UInt64 = 0
    var identifier = IdentifierStats()
    var processesCached: UInt64 = 0
    var buckets: [BucketCounters] = []
    var newFlowNs = HistogramRecord()
    /// `handleNewFlow`'s time for the flows where the flow-time cache missed a process.
    var newFlowWithMissNs = HistogramRecord()
    /// The flow-time identifier (finding F1): its cache, its queue, and their counts.
    var flowTime = FlowTimeStats()
    /// The background reader (rulings G3, K5): its timer's interval and runs, what became of the processes the cache
    /// missed, by short-name class; `proc_pidpath`'s time alone, off the hot path; and the time from a flow to the
    /// reader turning to its entry. Read each histogram's `maxNs` as well as its percentiles.
    var queuedRead = QueuedReadStats()
    var pathReadNs = HistogramRecord()
    var flowToReadNs = HistogramRecord()
    /// How many calls of `handleNewFlow` ran at once (ruling D8).
    var newFlowCalls = NewFlowCallStats()
    var usage = UsageRecord()
    var sandbox: [SandboxProbeResult] = []
    /// Calls of the four data callbacks, all together: zero while no data mode has been set (`FilterState`).
    var dataCallbacks: UInt64 = 0
    /// The data mode in force when the snapshot was taken, its scope, and the milliseconds it had left; and the modes
    /// the host set since the filter started (piece E1).
    var dataMode = DataMode.off
    var dataScope = DataScope.labPort
    var dataModeMsLeft: UInt64 = 0
    var modesSet: UInt64 = 0
    /// The data callbacks' counts, the bytes they were shown by the flow's bucket at flow time (one count per bucket in
    /// the order of `PathBucket.allCases`, then the flows whose bucket was not known at flow time), and their time,
    /// from the callback's start to its counts.
    var data = DataCallbackStats()
    var dataInboundBytesByBucket = BucketTotals().record
    var dataOutboundBytesByBucket = BucketTotals().record
    var dataCallbackNs = HistogramRecord()
    /// The first-bytes mode's counts (piece E2): one record per bucket in the order of `PathBucket.allCases`, then the
    /// flows whose bucket was not known at flow time.
    var firstBytes = FirstChunkTotals().report
    /// The inbound chunks and bytes of the flows to port 53 and 853 (ruling D5), in the same order.
    var dnsInboundByBucket = DNSInboundTotals().report
    /// The flows to the lab's port since the last reset, one row each, at most 32, and those that found no row.
    var labFlows: [LabFlowRow] = []
    var labFlowsNotKept: UInt64 = 0
    /// The programs of the `chrome` bucket, by the name of the file each runs (piece E2): the one text a report holds
    /// that is not a case name (`ObservedName`).
    var chromePrograms = ProgramNamesRecord()
    /// The time a report from the system takes, from the callback's start to its counts; and the ages, at their close,
    /// of the flows whose close came without counts, of those the table held (piece E3).
    var reportNs = HistogramRecord()
    var closedWithoutBytesAgeNs = HistogramRecord()
    /// The filter's own process number, for the session's drills, which name that one process. No other program's is
    /// ever in a report.
    var extensionPID: Int32 = 0
    var counterResets: UInt64 = 0
}

/// What a snapshot copies of the hot path's state while it holds the `state` lock, which the hot path and the data
/// callbacks take: fixed fields only, with the histograms, the counts by bucket and the lab's rows held inline, so that
/// the copy allocates nothing. The report's arrays are built from it after the lock is let go (`FilterSnapshot.fill`).
/// A test holds it to a type with no reference in it, whose copy is a plain copy of its bytes.
struct HotCounts: Sendable {
    var firstFlow: ClockReading?
    var scenario: Scenario
    var flows: FlowCounters
    var reports: ReportCounters
    var table: TableStats
    var batchCapacity: UInt64
    var newFlowNs: Log2Histogram
    var newFlowWithMissNs: Log2Histogram
    var flowTime: FlowTimeStats
    var calls: NewFlowCallStats
    var dataCallbacks: UInt64
    var data: DataCallbackStats
    var dataInboundByBucket: BucketTotals
    var dataOutboundByBucket: BucketTotals
    var dataCallbackNs: Log2Histogram
    var firstChunks: FirstChunkTotals
    var dnsInbound: DNSInboundTotals
    var labRows: LabRows
    var reportNs: Log2Histogram
    var closedWithoutBytesAgeNs: Log2Histogram
    var counterResets: UInt64

    /// The copy. Called under the `state` lock, with the state borrowed, never copied whole: it copies fixed fields,
    /// and reads nothing of the flow table, the batch, the flow-time cache or its queue but their numbers. It allocates
    /// nothing and makes no system call.
    init(_ state: borrowing FilterState) {
        firstFlow = state.firstFlow
        scenario = state.scenario
        flows = state.flows
        reports = state.reports
        table = state.tableStats
        batchCapacity = UInt64(state.batch.capacity)
        newFlowNs = state.newFlowNs
        newFlowWithMissNs = state.newFlowWithMissNs
        flowTime = state.hot.report
        calls = state.calls
        dataCallbacks = state.dataCallbacks
        data = state.data
        dataInboundByBucket = state.dataInboundByBucket
        dataOutboundByBucket = state.dataOutboundByBucket
        dataCallbackNs = state.dataCallbackNs
        firstChunks = state.firstChunks
        dnsInbound = state.dnsInbound
        labRows = state.labRows
        reportNs = state.reportNs
        closedWithoutBytesAgeNs = state.closedWithoutBytesAgeNs
        counterResets = state.counterResets
    }
}

extension FilterSnapshot {
    /// Builds the report's part of the hot path's counts from their copy, after the `state` lock is let go: here, and
    /// not under the lock, the arrays of five histograms, of two counts by bucket, of the first-bytes and DNS records
    /// and of the lab's rows are allocated.
    mutating func fill(from counts: HotCounts) {
        firstFlow = counts.firstFlow
        scenario = counts.scenario
        flows = counts.flows
        reports = counts.reports
        table = counts.table
        batchCapacity = counts.batchCapacity
        newFlowNs = counts.newFlowNs.record
        newFlowWithMissNs = counts.newFlowWithMissNs.record
        flowTime = counts.flowTime
        newFlowCalls = counts.calls
        dataCallbacks = counts.dataCallbacks
        data = counts.data
        dataInboundBytesByBucket = counts.dataInboundByBucket.record
        dataOutboundBytesByBucket = counts.dataOutboundByBucket.record
        dataCallbackNs = counts.dataCallbackNs.record
        firstBytes = counts.firstChunks.report
        dnsInboundByBucket = counts.dnsInbound.report
        labFlows = counts.labRows.report
        labFlowsNotKept = counts.labRows.notKept
        reportNs = counts.reportNs.record
        closedWithoutBytesAgeNs = counts.closedWithoutBytesAgeNs.record
        counterResets = counts.counterResets
    }

    /// Copies the data mode in force at `now`, on the continuous clock, and how long it has left.
    mutating func fill(from modes: ModeState, now: UInt64) {
        let inForce = modes.current(now: now)
        dataMode = inForce.mode
        dataScope = inForce.scope
        dataModeMsLeft = modes.remaining(now: now) / 1_000_000
        modesSet = modes.accepted
    }

    /// Copies the background identifier's and the background reader's counts, and the `chrome` bucket's programs.
    mutating func fill(from identification: IdentificationState) {
        identifier = identification.identifier.stats
        processesCached = UInt64(identification.identifier.cached)
        buckets = identification.buckets
        queuedRead = identification.reads.stats
        pathReadNs = identification.reads.pathReadNs.record
        flowToReadNs = identification.reads.flowToReadNs.record
        chromePrograms = identification.programs.report
    }
}
