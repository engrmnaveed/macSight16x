// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import ServiceManagement
import SystemExtensions

/// The host's state and its buttons' work.
@MainActor
@Observable
final class HostModel {
    /// The most events kept; the oldest go first.
    static let eventLimit = 1000

    /// The client's identifier: the host's own with the spike's suffix, as project.yml names it.
    let extensionIdentifier: String?
    private(set) var events: [HostEvent] = []
    /// The client's newest report as lines, from the last **Status** or **Save report** that could read it.
    private(set) var reportLines: [String] = []
    @ObservationIgnored private var nextEvent = 0
    @ObservationIgnored private var requests: [ExtensionRequests] = []

    init() {
        extensionIdentifier = Bundle.main.bundleIdentifier.map { $0 + ".endpointsecurity" }
        record(.hostStarted)
    }

    func record(_ kind: HostEventKind, _ words: [any HostWord] = [], _ numbers: [Int64] = []) {
        events.append(HostEvent(id: nextEvent, timeMs: Self.nowMs, kind: kind, words: words, numbers: numbers))
        nextEvent += 1
        if events.count > Self.eventLimit {
            events.removeFirst(events.count - Self.eventLimit)
        }
    }

    /// The wall clock, in milliseconds since 1970.
    private static var nowMs: Int64 {
        Int64(Date.now.timeIntervalSince1970 * 1000)
    }

    /// A moment as the window shows it: hours, minutes and seconds of the Mac's own time.
    static func time(_ milliseconds: Int64) -> String {
        Date(timeIntervalSince1970: Double(milliseconds) / 1000).formatted(date: .omitted, time: .standard)
    }

    // MARK: The system extension

    func activate() {
        submit(.activation, asked: .activationAsked) { identifier in
            OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        }
    }

    func deactivate() {
        submit(.deactivation, asked: .deactivationAsked) { identifier in
            OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: identifier, queue: .main)
        }
    }

    /// Asks the system for the client's state (enabled, awaiting approval, uninstalling, and its version stamp), reads
    /// the client's report to say whether it is at work, and reads the host's own permissions and its state as a
    /// startup item. It asks for nothing and changes nothing.
    func status() {
        submit(.properties, asked: .statusAsked) { identifier in
            OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: identifier, queue: .main)
        }
        if let found = readReport() {
            let health = ClientHealth(found.report, nowMs: Self.nowMs)
            record(health.isReporting ? .clientReporting : .clientNotReporting, [], health.numbers)
        }
        recordStartupItemState()
        Task {
            for prompt in PermissionPrompt.all {
                if let state = prompt.state {
                    await record(.permissionState, [prompt.kind, state()])
                }
            }
        }
    }

    private func submit(
        _ kind: ExtensionRequests.Kind,
        asked: HostEventKind,
        _ make: (String) -> OSSystemExtensionRequest
    ) {
        guard let identifier = extensionIdentifier else {
            record(.extensionNotEmbedded)
            return
        }
        let request = make(identifier)
        let delegate = ExtensionRequests(kind: kind) { [weak self] event, numbers in
            self?.record(event, [], numbers)
        }
        requests.append(delegate)
        request.delegate = delegate
        record(asked)
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    // MARK: The report

    /// Saves the client's report, as it was read, and the host's own events in the host's own folder. Without a report
    /// that can be read, the events are saved alone.
    func saveReport() {
        let found = readReport()
        guard let prefix = Bundle.main.bundleIdentifier else {
            record(.extensionNotEmbedded)
            return
        }
        do {
            let folder = try ReportFiles.ownFolder(prefix: prefix)
            try ReportFiles.save(found, events: events, stamp: ReportFiles.stamp(.now), in: folder)
            record(.reportSaved, [], [Int64(found?.data.count ?? 0)])
        } catch let failure as ReportFailure {
            record(failure.kind, [], failure.numbers)
        } catch {
            record(.reportNotSaved, [], [ErrorCodes.code(of: error)])
        }
    }

    private func readReport() -> ClientReport? {
        guard let identifier = extensionIdentifier else {
            record(.extensionNotEmbedded)
            return nil
        }
        do {
            let found = try ReportFiles.read(clientIdentifier: identifier)
            reportLines = ReportSummary.lines(of: found.report, time: Self.time)
            return found
        } catch {
            record(error.kind, [], error.numbers)
            return nil
        }
    }

    // MARK: The host's own permissions

    /// Asks for one permission, and records what the call that asked came back with. Whatever the answer, the host uses
    /// the permission for nothing.
    func ask(_ prompt: PermissionPrompt) {
        record(.promptAsked, [prompt.kind])
        Task {
            await record(.promptReturned, [prompt.kind, prompt.ask()])
        }
    }

    /// Tries to open each permission database, which works only with Full Disk Access, if at all.
    func tryPermissionDatabases() {
        Task {
            let found = await Self.databases()
            record(.databaseTried, [PermissionDatabase.systemWide], found.systemWide.numbers)
            record(.databaseTried, [PermissionDatabase.accountClassic], found.accountClassic.numbers)
            record(.containersListed, [], [
                found.search.error == 0 ? 1 : 0, Int64(found.search.paths.count), Int64(found.search.error),
            ])
            for attempt in found.containers {
                record(.databaseTried, [PermissionDatabase.accountContainer], attempt.numbers)
            }
        }
    }

    private struct DatabaseFindings {
        let systemWide: DatabaseAttempt
        let accountClassic: DatabaseAttempt
        let search: ContainerSearch
        let containers: [DatabaseAttempt]
    }

    /// Runs away from the main thread, since the system may hold an open while it asks the person.
    @concurrent
    private nonisolated static func databases() async -> DatabaseFindings {
        let search = PermissionDatabases.search()
        return DatabaseFindings(
            systemWide: PermissionDatabases.attempt(PermissionDatabases.systemWide),
            accountClassic: PermissionDatabases.attempt(PermissionDatabases.accountClassic(home: NSHomeDirectory())),
            search: search,
            containers: search.paths.map(PermissionDatabases.attempt)
        )
    }

    // MARK: The host as a startup item

    func addStartupItem() {
        do {
            try SMAppService.mainApp.register()
            record(.startupItemAdded)
        } catch {
            record(.startupItemNotAdded, [], [ErrorCodes.code(of: error)])
        }
        recordStartupItemState()
    }

    func removeStartupItem() {
        do {
            try SMAppService.mainApp.unregister()
            record(.startupItemRemoved)
        } catch {
            record(.startupItemNotRemoved, [], [ErrorCodes.code(of: error)])
        }
        recordStartupItemState()
    }

    private func recordStartupItemState() {
        record(.startupItemState, [], [Int64(SMAppService.mainApp.status.rawValue)])
    }
}
