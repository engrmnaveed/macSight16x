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
    var peerCheck = PeerCheck.noTeam
    var connectionsAccepted: UInt64 = 0
    var sandbox: [SandboxProbeResult] = []
}

/// The filter's state and its work off the hot path, shared by the provider, the timers and the XPC service.
///
/// Four locks, nested only in one order (identification, then the path buffer's, then state):
/// - `state` is the only lock the hot path takes, and every holder of it only copies or adds numbers, never across a
///   system call;
/// - `pathBuffer` guards the one path buffer, and is held across the background reader's path reads. Only the reader
///   takes it, on `queue`, so it is never waited for;
/// - `identification` is held by the background reader and the pass once a second, which read processes, and by
///   snapshots and resets;
/// - `start` holds what the start learned.
final class FilterCore: Sendable {
    private let state = Mutex(FilterState())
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
    /// Wakes the background reader on `queue` (ruling G2).
    private let wake: ReaderWake

    init() {
        logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "s1.filter", category: "S1")
        wake = ReaderWake(queue: queue)
        let build = BuildStamp.parse(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        start.withLock {
            $0.started = ClockReading.now()
            $0.build = build
        }
        wake.start { [weak self] in self?.readQueued() }
    }

    // MARK: The hot path and the system's reports

    /// Looks a new flow's processes up in the flow-time cache, queues those it does not know and wakes the background
    /// reader (`FlowTimeIdentification`). Called from `handleNewFlow`: the `state` lock once, then the wake, outside
    /// it. Reads no process.
    func identify(_ flow: NewFlow, began: UInt64) -> FlowIdentity {
        FlowTimeIdentification.identify(flow, began: began, state: state, wake: wake)
    }

    /// Counts a new flow. Called from `handleNewFlow`: one lock, held for a few hundred instructions at most.
    func recordNewFlow(_ flow: NewFlow, inFlight: Int, began: UInt64) {
        state.withLock { $0.recordNewFlow(flow, inFlight: inFlight, began: began) }
    }

    func recordReport(_ report: ReportFacts) {
        state.withLock { $0.recordReport(report) }
    }

    func countDataCallback() {
        state.withLock { $0.dataCallbacks &+= 1 }
    }

    // MARK: Off the hot path

    /// The background reader's run (`BackgroundWork.readQueued`). Runs on `queue`, when `handleNewFlow` wakes it.
    func readQueued() {
        BackgroundWork.readQueued(
            state: state, identification: identification, buffer: pathBuffer, reader: LiveProcessReader()
        )
    }

    /// The reader's run, then the batch: each of its flows put in a bucket (`BackgroundWork.pass`). Runs on `queue`
    /// once a second.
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
        snapshot.usage = UsageRecord.current()
        let facts = start.withLock { $0 }
        snapshot.build = facts.build
        snapshot.extensionStarted = facts.started
        snapshot.settings = facts.settings
        snapshot.settingsErrorCode = facts.settingsErrorCode
        snapshot.peerCheck = facts.peerCheck
        snapshot.connectionsAccepted = facts.connectionsAccepted
        snapshot.sandbox = facts.sandbox
        state.withLock { snapshot.fill(from: $0) }
        identification.withLock { snapshot.fill(from: $0) }
        snapshot.taken = ClockReading.now()
        return try? JSONEncoder().encode(snapshot)
    }

    /// One line in the unified log, numbers only, every 60 seconds.
    func logSummary() {
        var flows: UInt64 = 0
        var p99: UInt64 = 0
        var denied: UInt64 = 0
        var notKept: UInt64 = 0
        var closed: UInt64 = 0
        state.withLock { state in
            flows = state.flows.flows
            p99 = state.newFlowNs.quantile(0.99)
            denied = state.flows.startDenied
            notKept = state.tableStats.full &+ state.flows.batchFull
            closed = state.reports.flowClosed
        }
        let pathReadMax = identification.withLock { $0.reads.pathReadNs.largest }
        logger.notice(
            """
            S1 flows=\(flows, privacy: .public) newFlowP99Ns=\(p99, privacy: .public) \
            startDenied=\(denied, privacy: .public) notKept=\(notKept, privacy: .public) \
            closed=\(closed, privacy: .public) pathReadMaxNs=\(pathReadMax, privacy: .public)
            """
        )
    }
}
