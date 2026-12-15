// SPDX-License-Identifier: Apache-2.0

/// How the filter's settings went at start.
enum SettingsOutcome: String, ReportEnum {
    case notApplied
    /// The loopback rules and the default action were applied.
    case loopbackRules
    /// The loopback rules were refused, so the system's default settings stayed: every flow but loopback.
    case rulesRefused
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
    var startReadNs = HistogramRecord()
    /// The flow-time identifier (finding F1): its cache, its queue, and their counts.
    var flowTime = FlowTimeStats()
    /// The background reader (ruling G3): what became of the processes the cache missed, by short-name class;
    /// `proc_pidpath`'s time alone, off the hot path; and the time from a flow to the read of its process. Read each
    /// histogram's `maxNs` as well as its percentiles.
    var queuedRead = QueuedReadStats()
    var pathReadNs = HistogramRecord()
    var flowToReadNs = HistogramRecord()
    /// How many calls of `handleNewFlow` ran at once (ruling D8).
    var newFlowCalls = NewFlowCallStats()
    var usage = UsageRecord()
    var sandbox: [SandboxProbeResult] = []
    var dataCallbacks: UInt64 = 0
    var counterResets: UInt64 = 0
}

extension FilterSnapshot {
    /// Copies the hot path's counts. Called under the filter's lock: it copies fixed fields and builds three small
    /// arrays, and reads nothing of the flow table, the flow-time cache or its queue but their numbers.
    mutating func fill(from state: FilterState) {
        firstFlow = state.firstFlow
        scenario = state.scenario
        flows = state.flows
        reports = state.reports
        table = state.tableStats
        batchCapacity = UInt64(state.batch.capacity)
        newFlowNs = state.newFlowNs.record
        newFlowWithMissNs = state.newFlowWithMissNs.record
        startReadNs = state.startReadNs.record
        flowTime = state.hot.report
        newFlowCalls = state.calls
        dataCallbacks = state.dataCallbacks
        counterResets = state.counterResets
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
