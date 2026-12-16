// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SystemExtensions

/// What the host records, by fixed names: never a path, a name or an identifier it was given.
enum HostEventKind: String, Sendable {
    case hostStarted
    case extensionNotEmbedded
    case activationAsked
    case activationNeedsApproval
    case activationReplacing
    case activationCompleted
    case activationCompletesAfterRestart
    case activationFailed
    case deactivationAsked
    case deactivationNeedsApproval
    case deactivationCompleted
    case deactivationCompletesAfterRestart
    case deactivationFailed
    case statusAsked
    case statusFound
    case statusFailed
    case reportMissing
    case reportTooLarge
    case reportNotDecoded
    case reportNotSaved
    case reportSaved
}

/// One event: its kind, and its numbers (an error's code, a state as 0 or 1, a version stamp).
struct HostEvent: Identifiable, Sendable {
    let id: Int
    let kind: HostEventKind
    let numbers: [Int64]
}

/// The host's state and its buttons' work.
@MainActor
@Observable
final class HostModel {
    /// The most events kept; the oldest go first.
    static let eventLimit = 1000

    /// The client's identifier: the host's own with the spike's suffix, as project.yml names it.
    let extensionIdentifier: String?
    private(set) var events: [HostEvent] = []
    @ObservationIgnored private var nextEvent = 0
    @ObservationIgnored private var requests: [ExtensionRequests] = []

    init() {
        extensionIdentifier = Bundle.main.bundleIdentifier.map { $0 + ".endpointsecurity" }
        record(.hostStarted)
    }

    func record(_ kind: HostEventKind, _ numbers: [Int64] = []) {
        events.append(HostEvent(id: nextEvent, kind: kind, numbers: numbers))
        nextEvent += 1
        if events.count > Self.eventLimit {
            events.removeFirst(events.count - Self.eventLimit)
        }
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

    /// Asks the system for the client's state: enabled, awaiting approval, uninstalling, and its version stamp.
    func status() {
        submit(.properties, asked: .statusAsked) { identifier in
            OSSystemExtensionRequest.propertiesRequest(forExtensionWithIdentifier: identifier, queue: .main)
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
            self?.record(event, numbers)
        }
        requests.append(delegate)
        request.delegate = delegate
        record(asked)
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    // MARK: The report

    /// Copies the client's report to the host's own folder, `~/Library/Application Support/<prefix>/S6/`, once it is
    /// no larger than the client ever writes and decodes as a report.
    func saveReport() {
        guard let identifier = extensionIdentifier, let prefix = Bundle.main.bundleIdentifier else {
            record(.extensionNotEmbedded)
            return
        }
        let source = URL(filePath: "/Library/Application Support", directoryHint: .isDirectory)
            .appending(path: identifier, directoryHint: .isDirectory)
            .appending(path: ReportFile.name, directoryHint: .notDirectory)
        let size: Int
        do {
            let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let found = values.fileSize else {
                record(.reportMissing)
                return
            }
            size = found
        } catch {
            record(.reportMissing, [ErrorCodes.code(of: error)])
            return
        }
        guard size <= ReportFile.largestBytes else {
            record(.reportTooLarge)
            return
        }
        let data: Data
        do {
            data = try Data(contentsOf: source, options: .uncached)
            _ = try JSONDecoder().decode(S6Report.self, from: data)
        } catch {
            record(.reportNotDecoded, [ErrorCodes.code(of: error)])
            return
        }
        do {
            let folder = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            .appending(path: prefix, directoryHint: .isDirectory)
            .appending(path: "S6", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let saved = folder.appending(path: "s6-report-\(nextEvent).json", directoryHint: .notDirectory)
            try data.write(to: saved, options: [.atomic, .withoutOverwriting])
            record(.reportSaved, [Int64(size)])
        } catch {
            record(.reportNotSaved, [ErrorCodes.code(of: error)])
        }
    }
}

/// An error as its number, never its message.
enum ErrorCodes {
    static func code(of error: any Error) -> Int64 {
        Int64((error as NSError).code)
    }
}
