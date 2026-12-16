// SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension
import Observation
import SystemExtensions

/// The host's state and its buttons' work. Everything it records is a fixed event with numbers (`HostEvent`).
@MainActor
@Observable
final class HostModel {
    /// The most events and snapshots kept; the oldest go first.
    static let eventLimit = 5000
    static let snapshotLimit = 500

    let facts = HostFacts.read()
    /// When this launch began. The report's file is named for it: one file per launch, rewritten in place.
    let launched = ClockReading.now()
    private(set) var events: [HostEvent] = []
    private(set) var snapshots: [FilterSnapshot] = []
    private(set) var filterEnabled: Bool?
    private(set) var running = Scenario.none
    private(set) var lastSavedFile: String?
    var chosen = Scenario.idle
    /// The data mode and scope chosen in the window (piece E1): the lab port first (ruling D4).
    var chosenMode = DataMode.outbound256KiB
    var chosenScope = DataScope.labPort
    /// Whether a loopback request waits for its reply; the buttons are disabled until it comes or the host gives up
    /// (`HostWaits.replySeconds`). The filter's settings are the last snapshot's, never the host's own last request.
    private(set) var loopbackRequestPending = false
    /// A plain message for the loopback line when the host gave up on a request, until the next one.
    private(set) var loopbackNotice: String?
    /// Whether the second snapshot (piece E2), ten seconds after the first, is still to come. Reset counters waits.
    private(set) var secondSnapshotPending = false

    @ObservationIgnored private var loopbackWait = ReplyWait()
    @ObservationIgnored private var secondSnapshotWait = ReplyWait()
    @ObservationIgnored private var requestDelegates: [ExtensionRequestDelegate] = []
    @ObservationIgnored private var clients = ClientSlot<FilterClient>()
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        record(.hostStarted, detail: facts.build?.number ?? -1)
        if facts.extensionIdentifier == nil {
            record(.extensionNotEmbedded)
        }
        if facts.connection == nil {
            record(.peerCheckUnavailable)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .NEFilterConfigurationDidChange, object: nil, queue: .main
        ) { @Sendable [weak self] _ in
            // The block is sendable in the SDK, and the queue given is the main one, so this runs on the main thread.
            MainActor.assumeIsolated {
                self?.refreshStatus(after: .filterConfigurationChanged)
            }
        }
        refreshStatus(after: .filterStatus)
    }

    func record(
        _ kind: HostEventKind, domain: ErrorDomainKind = .none, code: Int64 = 0, detail: Int64 = 0
    ) {
        events.append(HostEvent(
            kind: kind, time: ClockReading.now(), domain: domain, code: code, detail: detail, scenario: running
        ))
        if events.count > Self.eventLimit {
            events.removeFirst(events.count - Self.eventLimit)
        }
    }

    private func record(_ kind: HostEventKind, error: Error?) {
        let (domain, code) = ErrorCodes.of(error)
        record(kind, domain: domain, code: code)
    }

    // MARK: The app group

    /// Asks the system for the app group's container. A button does this, never launch: the system makes the
    /// container if it is not there, and may ask the person (question 21, AG-3).
    func checkGroupContainer() {
        guard let request = facts.groupRequest else {
            record(.appGroupNotAsked)
            return
        }
        let answer = GroupContainerCheck.ask(request)
        record(.appGroupContainer, code: answer.available ? 1 : 0, detail: answer.hasTeamPrefix ? 1 : 0)
    }

    // MARK: The system extension

    func activate() {
        submit(.activation)
    }

    func deactivate() {
        submit(.deactivation)
    }

    private func submit(_ kind: ExtensionRequestDelegate.Kind) {
        guard let identifier = facts.extensionIdentifier else {
            record(.extensionNotEmbedded)
            return
        }
        let request = switch kind {
        case .activation: OSSystemExtensionRequest.activationRequest(
                forExtensionWithIdentifier: identifier,
                queue: .main
            )
        case .deactivation: OSSystemExtensionRequest.deactivationRequest(
                forExtensionWithIdentifier: identifier, queue: .main
            )
        }
        let delegate = ExtensionRequestDelegate(kind: kind) { [weak self] kind, domain, code, detail in
            self?.record(kind, domain: domain, code: code, detail: detail)
        }
        requestDelegates.append(delegate)
        request.delegate = delegate
        record(kind == .activation ? .activationRequested : .deactivationRequested)
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    // MARK: The filter configuration

    /// Saves a filter configuration for the embedded extension and turns it on. macOS then asks the person to allow
    /// it; that question is the system's own.
    func enableFilter() {
        guard let identifier = facts.extensionIdentifier else {
            record(.extensionNotEmbedded)
            return
        }
        let description = facts.productName + " (S1 spike)"
        withLoadedManager { [weak self] manager in
            // A new configuration each time, so that nothing an earlier one set is kept: it filters sockets, with this
            // extension as its data provider, and asks for nothing else.
            let configuration = NEFilterProviderConfiguration()
            configuration.filterSockets = true
            configuration.filterDataProviderBundleIdentifier = identifier
            manager.providerConfiguration = configuration
            manager.localizedDescription = description
            manager.isEnabled = true
            manager.saveToPreferences { @Sendable [weak self] error in
                Task { @MainActor in
                    self?.record(error == nil ? .filterEnableSaved : .filterEnableFailed, error: error)
                    self?.refreshStatus(after: nil)
                }
            }
        }
    }

    func disableFilter() {
        withLoadedManager { [weak self] manager in
            manager.isEnabled = false
            manager.saveToPreferences { @Sendable [weak self] error in
                Task { @MainActor in
                    self?.record(error == nil ? .filterDisableSaved : .filterDisableFailed, error: error)
                    self?.refreshStatus(after: nil)
                }
            }
        }
    }

    func removeConfiguration() {
        withLoadedManager { [weak self] manager in
            manager.removeFromPreferences { @Sendable [weak self] error in
                Task { @MainActor in
                    self?.record(error == nil ? .filterRemoved : .filterRemoveFailed, error: error)
                    self?.refreshStatus(after: nil)
                }
            }
        }
    }

    /// Loads the configuration, then does `work` on the main actor. The SDK neither marks the completion handlers of
    /// `NEFilterManager` sendable nor says which queue calls them, so each one here is `@Sendable` and goes to the main
    /// actor by itself.
    private func withLoadedManager(_ work: @escaping @MainActor (NEFilterManager) -> Void) {
        NEFilterManager.shared().loadFromPreferences { @Sendable [weak self] error in
            Task { @MainActor in
                guard error == nil else {
                    self?.record(.filterLoadFailed, error: error)
                    return
                }
                work(NEFilterManager.shared())
            }
        }
    }

    /// Reads whether a configuration exists and is on, and records it as `kind` when one is given.
    private func refreshStatus(after kind: HostEventKind?) {
        withLoadedManager { [weak self] manager in
            let exists = manager.providerConfiguration != nil
            self?.filterEnabled = exists ? manager.isEnabled : nil
            if let kind {
                self?.record(kind, code: exists ? 1 : 0, detail: manager.isEnabled ? 1 : 0)
            }
        }
    }

    // MARK: The filter's numbers, over XPC

    /// The client in place, or a new one. After an interruption or an invalidation the client is let go, so the next
    /// request opens a fresh connection: a message on an interrupted connection may reach no filter at all (session 1,
    /// where the filter had been replaced in between).
    private func connectedClient() -> FilterClient? {
        if let client = clients.client {
            return client
        }
        guard let connection = facts.connection else {
            record(.peerCheckUnavailable)
            return nil
        }
        return clients.fill { owner in
            let ended: @MainActor (HostEventKind) -> Void = { [weak self] ending in
                self?.clientEnded(ending, owner: owner)
            }
            return FilterClient(serviceName: connection.serviceName, requirement: connection.requirement, ended: ended)
        }
    }

    /// Records how a client's connection ended, and lets that client go if it is still the one in place. A newer
    /// client is never touched. The connection let go is closed, so it is invalidated and its handlers are released;
    /// its invalidation is then recorded too, and clears nothing.
    private func clientEnded(_ ending: HostEventKind, owner: UInt64) {
        record(ending)
        clients.clear(owner: owner)?.close()
    }

    /// Asks for a snapshot, and, once it is received, for a second one `HostWaits.secondSnapshotSeconds` later.
    func takeSnapshot() {
        connectedClient()?.snapshot { [weak self] data in
            guard let self, let snapshot = keep(data, failure: .snapshotFailed) else {
                return
            }
            record(.snapshotReceived, code: Int64(clamping: snapshot.flows.flows))
            writeReport(announce: false)
            awaitSecondSnapshot()
        }
    }

    func resetCounters() {
        guard !secondSnapshotPending else {
            return
        }
        connectedClient()?.resetCounters { [weak self] done in
            self?.record(done ? .countersReset : .countersResetFailed)
        }
    }

    func startScenario() {
        mark(chosen, starting: true)
    }

    func endScenario() {
        mark(.none, starting: false)
    }

    /// Marks a scenario as running, or the running one as ended. Each event carries the scenario it belongs to.
    private func mark(_ scenario: Scenario, starting: Bool) {
        if starting {
            running = scenario
            record(.scenarioStarted)
        } else {
            record(.scenarioEnded)
            running = .none
        }
        connectedClient()?.mark(scenario) { [weak self] done in
            if !done {
                self?.record(.scenarioMarkFailed)
            }
        }
    }

    // MARK: The report

    /// Writes the report now. The host also writes it by itself after each snapshot it receives.
    func saveReport() {
        writeReport(announce: true)
    }

    /// Writes this launch's one report file again, whole and atomically, with every event and snapshot so far. A press
    /// of Save report records `reportSaved`; a write after a snapshot records only a failure, so that the event list is
    /// not doubled.
    private func writeReport(announce: Bool) {
        let report = HostReport(
            osVersion: OSVersionRecord.current(),
            hostBuild: facts.build,
            saved: ClockReading.now(),
            events: events,
            snapshots: snapshots
        )
        do {
            lastSavedFile = try ReportStore.save(report, folderName: facts.identifier, launched: launched)
            if announce {
                record(.reportSaved, code: Int64(events.count), detail: Int64(snapshots.count))
            }
        } catch {
            record(.reportSaveFailed, error: error)
        }
    }
}

// MARK: The second snapshot (piece E2)

extension HostModel {
    /// Keeps a snapshot the filter sent, or records `failure` and keeps nothing. A snapshot kept ends the loopback
    /// line's notice, so that the line shows that snapshot's settings.
    private func keep(_ data: Data?, failure: HostEventKind) -> FilterSnapshot? {
        guard let data, data.count <= ControlProtocol.snapshotLimit,
              let snapshot = try? JSONDecoder().decode(FilterSnapshot.self, from: data),
              snapshot.format == ReportFormat.version
        else {
            record(failure)
            return nil
        }
        snapshots.append(snapshot)
        snapshots.removeFirst(max(0, snapshots.count - Self.snapshotLimit))
        loopbackNotice = nil
        return snapshot
    }

    /// Waits `HostWaits.secondSnapshotSeconds`, then asks for the second snapshot, unless a newer snapshot took its
    /// place; gives it up after `HostWaits.replySeconds` more.
    private func awaitSecondSnapshot() {
        let number = secondSnapshotWait.begin()
        secondSnapshotPending = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(HostWaits.secondSnapshotSeconds))
            guard let self, secondSnapshotWait.waiting == number else {
                return
            }
            connectedClient()?.snapshot { [weak self] data in
                guard let self else {
                    return
                }
                let waited = secondSnapshotWait.end(number)
                secondSnapshotPending = secondSnapshotWait.isWaiting
                if let snapshot = keep(data, failure: .followUpSnapshotFailed) {
                    let flows = Int64(clamping: snapshot.flows.flows)
                    record(.followUpSnapshotReceived, code: flows, detail: waited ? 0 : 1)
                    writeReport(announce: false)
                }
            }
            try? await Task.sleep(for: .seconds(HostWaits.replySeconds))
            if secondSnapshotWait.end(number) {
                secondSnapshotPending = false
                record(.followUpSnapshotNoReply)
            }
        }
    }
}

// MARK: The data modes and the loopback rules

extension HostModel {
    /// Asks the filter to set the chosen data mode for ten minutes. The filter ends it by itself then.
    func setChosenMode() {
        setMode(chosenMode, scope: chosenScope)
    }

    /// Asks the filter to end any data mode now.
    func endMode() {
        setMode(.off, scope: chosenScope)
    }

    private func setMode(_ mode: DataMode, scope: DataScope) {
        let code = Int64(DataMode.allCases.firstIndex(of: mode) ?? -1)
        let detail = Int64(DataScope.allCases.firstIndex(of: scope) ?? -1)
        connectedClient()?.setMode(mode, scope: scope) { [weak self] done in
            self?.record(done ? .modeSet : .modeSetFailed, code: code, detail: detail)
        }
    }

    /// Asks the filter to apply its settings again, with the loopback rules (`enabled`) or without them (question 11),
    /// one request at a time; a wait ends by the reply or after `HostWaits.replySeconds`, with a plain message.
    func setLoopbackRules(_ enabled: Bool) {
        guard !loopbackRequestPending, let client = connectedClient() else {
            return
        }
        let number = loopbackWait.begin()
        loopbackRequestPending = true
        loopbackNotice = nil
        let code: Int64 = enabled ? 1 : 0
        client.setLoopbackRules(enabled) { [weak self] done in
            if self?.loopbackWait.end(number) == true {
                self?.loopbackRequestPending = false
            }
            self?.record(done ? .loopbackRulesSet : .loopbackRulesFailed, code: code)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(HostWaits.replySeconds))
            if let self, loopbackWait.end(number) {
                loopbackRequestPending = false
                loopbackNotice = "No answer from the filter in \(HostWaits.replySeconds) seconds. The buttons work "
                    + "again; take a snapshot to see the filter's settings."
                record(.loopbackRulesNoReply, code: code)
            }
        }
    }
}
