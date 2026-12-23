// SPDX-License-Identifier: Apache-2.0

import Foundation
import os
import Synchronization

/// What the filter learned while starting: numbers and fixed cases.
struct StartFacts: Sendable {
    var started = ClockReading()
    var build: BuildStamp?
    var settings = SettingsOutcome.notApplied
    var settingsErrorCode: Int64 = 0
    var settingsChanges: UInt64 = 0
    var peerCheck = PeerCheck.noTeam
    var connectionsAccepted: UInt64 = 0
    var sandbox: [SandboxProbeResult] = []
}

/// The filter's state and its work off the hot path, shared by the provider, the timers and the XPC service.
///
/// Five locks, nested only in one order (identification, then the path buffer's, then state); `modes` is never held
/// with another:
/// - `state` is the lock the hot path counts under. Every holder of it only copies or adds numbers (and a data
///   callback, for the first outbound chunk of a flow the first-bytes mode watched, copies that chunk's first five
///   bytes and looks at three), allocates nothing and makes no system call. A snapshot copies fixed fields under it
///   (`HotCounts`) and builds its arrays after;
/// - `modes` holds the data mode the host set. The hot path takes it once per new flow and per data callback, to read
///   the mode in force; the XPC service, to set one; a snapshot, to copy it. Each holder reads or writes a few numbers;
/// - `pathBuffer` guards the one path buffer, and is held across the background reader's process reads. Only the
///   reader takes it, on `queue`, so it is never waited for;
/// - `identification` is held by the background reader and the pass once a second, and by snapshots and resets;
/// - `start` holds what the start learned.
final class FilterCore: Sendable {
    private let state = Mutex(FilterState())
    /// The data mode, in memory only: a filter that starts again starts with none (ruling L-4).
    private let modes = Mutex(ModeState())
    /// The one path buffer, made here, once, when the filter starts (ruling C2), and used by the background reader
    /// alone (ruling G3).
    private let pathBuffer = Mutex(PathBuffer())
    private let identification = Mutex(IdentificationState())
    private let start = Mutex(StartFacts())
    private let logger: Logger
    /// How many calls of `handleNewFlow` are running (ruling D8).
    let newFlowCalls = NewFlowCalls()
    /// The queue of all work off the hot path: the background reader, the identifier, the summary and the write probe.
    let queue = DispatchQueue(label: "s1.filter.work", qos: .utility)

    init() {
        logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "s1.filter", category: "S1")
        let build = BuildStamp.parse(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        start.withLock {
            $0.started = ClockReading.now()
            $0.build = build
        }
    }

    // MARK: The hot path and the system's reports

    /// Looks a new flow's processes up in the flow-time cache and queues those it does not know
    /// (`FlowTimeIdentification`). Called from `handleNewFlow`: the `state` lock once. Reads no process and wakes no
    /// one: the reader's timer takes the queue.
    func identify(_ flow: NewFlow, began: UInt64) -> FlowIdentity {
        FlowTimeIdentification.identify(flow, began: began, state: state)
    }

    /// Counts a new flow, with the plan its data is watched with or `nil`, and how often its verdict asks for reports
    /// of it. Called from `handleNewFlow`: one lock, held for a few hundred instructions at most.
    func recordNewFlow(_ flow: NewFlow, inFlight: Int, began: UInt64, watched: PeekPlan?, reporting rate: ReportRate) {
        state.withLock {
            $0.recordNewFlow(flow, inFlight: inFlight, began: began, watched: watched, reporting: rate)
        }
    }

    /// Counts a report from the system; its callback began at `began`. Called from `handle(_ report:)`, at a flow's
    /// close and, for the flows a statistics mode asked about, while they are open: one lock.
    func recordReport(_ report: ReportFacts, began: UInt64) {
        state.withLock { $0.recordReport(report, began: began) }
    }

    /// The data mode in force now (`DataCallbacks.modeNow`). Called from `handleNewFlow`: the continuous clock, then
    /// the `modes` lock, held to compare two numbers.
    func modeNow() -> ModeInForce {
        DataCallbacks.modeNow(modes)
    }

    /// Counts a data callback's call and gives its answer in the mode in force (`DataCallbacks.record`). Called from
    /// the data callbacks, with the flow's key and the chunk, empty for the complete callbacks: the `modes` lock, then
    /// the `state` lock once.
    func recordData(_ callback: DataCallback, key: FlowKey, chunk: Data, began: UInt64) -> DataStep {
        DataCallbacks.record(
            callback, key: key, chunk: chunk, began: began, modes: modes, state: state, reader: LiveFirstChunkReader()
        )
    }

    /// Sets a data mode for ten minutes from now, or ends one with `off`. Called from the XPC service.
    func setMode(_ mode: DataMode, scope: DataScope) -> Bool {
        let now = continuousNanoseconds()
        return modes.withLock { $0.set(mode, scope: scope, now: now) }
    }

    /// Ends any data mode, at the filter's start and at its stop, without counting a mode set (`ModeState.end`).
    func endDataMode() {
        modes.withLock { $0.end() }
    }

    // MARK: Off the hot path

    /// The background reader's run (`BackgroundWork.readQueued`). Runs on `queue`, from the reader's timer, every
    /// `BackgroundWork.readerIntervalMs` milliseconds.
    func readQueued() {
        BackgroundWork.readQueued(
            state: state, identification: identification, buffer: pathBuffer, reader: LiveProcessReader()
        )
    }

    /// The batch and the queue taken together, the reader's run, then each of the batch's flows put in a bucket
    /// (`BackgroundWork.pass`). Runs on `queue` once a second.
    func identifyPending() {
        BackgroundWork.pass(
            state: state,
            identification: identification,
            buffer: pathBuffer,
            reader: LiveProcessReader()
        )
    }

    func noteSettings(_ outcome: SettingsOutcome, errorCode: Int64) {
        start.withLock {
            $0.settings = outcome
            $0.settingsErrorCode = errorCode
        }
    }

    /// Notes how settings the host asked for went (`SettingsSwitch`), and counts the request.
    func noteSettingsChange(_ outcome: SettingsOutcome, errorCode: Int64) {
        start.withLock {
            $0.settings = outcome
            $0.settingsErrorCode = errorCode
            $0.settingsChanges &+= 1
        }
    }

    func notePeerCheck(_ check: PeerCheck) {
        start.withLock { $0.peerCheck = check }
    }

    func countConnection() {
        start.withLock { $0.connectionsAccepted &+= 1 }
    }

    /// The write probe at the four locations (question 18). `team` comes from this build's own signature.
    func runSandboxProbe(team: String?, hostIdentifier: String?) {
        let manager = FileManager.default
        let own = Bundle.main.bundleIdentifier ?? "s1.filter"
        let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let group = PeerRequirement.serviceName(ownTeam: team, hostIdentifier: hostIdentifier)
            .map { String($0.dropLast(PeerRequirement.filterSuffix.utf8.count)) }
        let groupURL = group.flatMap { manager.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        let teamPrefix = team.map { $0 + "." }
        let results = [
            SandboxProbe.run(.temporary, directory: manager.temporaryDirectory.appending(path: own)),
            SandboxProbe.run(.containerSupport, directory: support?.appending(path: own)),
            SandboxProbe.run(.appGroup, directory: groupURL, teamPrefix: teamPrefix),
            SandboxProbe.run(
                .systemSupport,
                directory: URL(filePath: "/Library/Application Support", directoryHint: .isDirectory)
                    .appending(path: own)
            ),
        ]
        start.withLock { $0.sandbox = results }
    }

    /// Marks the scenario the host says is running.
    func mark(_ scenario: Scenario) {
        state.withLock { $0.scenario = scenario }
    }

    func resetCounters() {
        state.withLock { $0.resetCounters() }
        identification.withLock { $0.resetCounters() }
    }

    /// Everything, as `FilterSnapshot` in JSON. Each lock is taken on its own, never one inside the other.
    func snapshotData() -> Data? {
        var snapshot = FilterSnapshot()
        snapshot.osVersion = OSVersionRecord.current()
        snapshot.extensionPID = ProcessInfo.processInfo.processIdentifier
        snapshot.usage = UsageRecord.current()
        let facts = start.withLock { $0 }
        snapshot.build = facts.build
        snapshot.extensionStarted = facts.started
        snapshot.settings = facts.settings
        snapshot.settingsErrorCode = facts.settingsErrorCode
        snapshot.settingsChanges = facts.settingsChanges
        snapshot.peerCheck = facts.peerCheck
        snapshot.connectionsAccepted = facts.connectionsAccepted
        snapshot.sandbox = facts.sandbox
        // Under the `state` lock, which the hot path and the data callbacks take, only a copy of fixed fields, with no
        // allocation; the report's arrays are built from the copy once the lock is let go.
        let counts = state.withLock { HotCounts($0) }
        snapshot.fill(from: counts)
        identification.withLock { snapshot.fill(from: $0) }
        let now = continuousNanoseconds()
        modes.withLock { snapshot.fill(from: $0, now: now) }
        snapshot.taken = ClockReading.now()
        return try? JSONEncoder().encode(snapshot)
    }

    /// One line in the unified log, numbers only, every 60 seconds.
    func logSummary() {
        var flows: UInt64 = 0
        var p99: UInt64 = 0
        var notKept: UInt64 = 0
        var closed: UInt64 = 0
        state.withLock { state in
            flows = state.flows.flows
            p99 = state.newFlowNs.quantile(0.99)
            notKept = state.tableStats.full &+ state.flows.batchFull
            closed = state.reports.flowClosed
        }
        let pathReadMax = identification.withLock { $0.reads.pathReadNs.largest }
        logger.notice(
            """
            S1 flows=\(flows, privacy: .public) newFlowP99Ns=\(p99, privacy: .public) \
            notKept=\(notKept, privacy: .public) \
            closed=\(closed, privacy: .public) pathReadMaxNs=\(pathReadMax, privacy: .public)
            """
        )
    }
}
