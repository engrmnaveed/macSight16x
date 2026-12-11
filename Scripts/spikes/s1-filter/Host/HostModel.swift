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
    private(set) var events: [HostEvent] = []
    private(set) var snapshots: [FilterSnapshot] = []
    private(set) var filterEnabled: Bool?
    private(set) var running = Scenario.none
    private(set) var lastSavedFile: String?
    var chosen = Scenario.idle

    @ObservationIgnored private var requestDelegates: [ExtensionRequestDelegate] = []
    @ObservationIgnored private var client: FilterClient?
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
        ) { [weak self] _ in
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
            manager.saveToPreferences { error in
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
            manager.saveToPreferences { error in
                Task { @MainActor in
                    self?.record(error == nil ? .filterDisableSaved : .filterDisableFailed, error: error)
                    self?.refreshStatus(after: nil)
                }
            }
        }
    }

    func removeConfiguration() {
        withLoadedManager { [weak self] manager in
            manager.removeFromPreferences { error in
                Task { @MainActor in
                    self?.record(error == nil ? .filterRemoved : .filterRemoveFailed, error: error)
                    self?.refreshStatus(after: nil)
                }
            }
        }
    }

    private func withLoadedManager(_ work: @escaping @MainActor (NEFilterManager) -> Void) {
        NEFilterManager.shared().loadFromPreferences { [weak self] error in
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

    private func connectedClient() -> FilterClient? {
        if let client {
            return client
        }
        guard let connection = facts.connection else {
            record(.peerCheckUnavailable)
            return nil
        }
        let ended: @MainActor (HostEventKind) -> Void = { [weak self] ending in
            self?.record(ending)
            if ending == .connectionInvalidated {
                self?.client = nil
            }
        }
        let made = FilterClient(serviceName: connection.serviceName, requirement: connection.requirement, ended: ended)
        client = made
        return made
    }

    func takeSnapshot() {
        connectedClient()?.snapshot { [weak self] data in
            guard let self else {
                return
            }
            guard let data, data.count <= ControlProtocol.snapshotLimit,
                  let snapshot = try? JSONDecoder().decode(FilterSnapshot.self, from: data),
                  snapshot.format == ReportFormat.version
            else {
                record(.snapshotFailed)
                return
            }
            snapshots.append(snapshot)
            if snapshots.count > Self.snapshotLimit {
                snapshots.removeFirst(snapshots.count - Self.snapshotLimit)
            }
            record(.snapshotReceived, code: Int64(clamping: snapshot.flows.flows))
        }
    }

    func resetCounters() {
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

    func saveReport() {
        let report = HostReport(
            osVersion: OSVersionRecord.current(),
            hostBuild: facts.build,
            saved: ClockReading.now(),
            events: events,
            snapshots: snapshots
        )
        do {
            lastSavedFile = try ReportStore.save(report, folderName: facts.identifier)
            record(.reportSaved, code: Int64(events.count), detail: Int64(snapshots.count))
        } catch {
            record(.reportSaveFailed, error: error)
        }
    }
}
