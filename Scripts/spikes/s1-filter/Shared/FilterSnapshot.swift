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

/// Everything the filter reports, at one moment. Numbers and fixed cases only (`ReportRecord`).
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
    var counterResets: UInt64 = 0
}

extension FilterSnapshot {
    /// Copies the hot path's counts. Called under the filter's `state` lock: it copies fixed fields and allocates the
    /// arrays of three histograms and of two counts by bucket, and reads nothing of the flow table, the flow-time cache
    /// or its queue but their numbers.
    mutating func fill(from state: FilterState) {
        firstFlow = state.firstFlow
        scenario = state.scenario
        flows = state.flows
        reports = state.reports
        table = state.tableStats
        batchCapacity = UInt64(state.batch.capacity)
        newFlowNs = state.newFlowNs.record
        newFlowWithMissNs = state.newFlowWithMissNs.record
        flowTime = state.hot.report
        newFlowCalls = state.calls
        dataCallbacks = state.dataCallbacks
        data = state.data
        dataInboundBytesByBucket = state.dataInboundByBucket.record
        dataOutboundBytesByBucket = state.dataOutboundByBucket.record
        dataCallbackNs = state.dataCallbackNs.record
        counterResets = state.counterResets
    }

    /// Copies the data mode in force at `now`, on the continuous clock, and how long it has left.
    mutating func fill(from modes: ModeState, now: UInt64) {
        let inForce = modes.current(now: now)
        dataMode = inForce.mode
        dataScope = inForce.scope
        dataModeMsLeft = modes.remaining(now: now) / 1_000_000
        modesSet = modes.accepted
    }

    /// Copies the background identifier's and the background reader's counts.
    mutating func fill(from identification: IdentificationState) {
        identifier = identification.identifier.stats
        processesCached = UInt64(identification.identifier.cached)
        buckets = identification.buckets
        queuedRead = identification.reads.stats
        pathReadNs = identification.reads.pathReadNs.record
        flowToReadNs = identification.reads.flowToReadNs.record
    }
}
