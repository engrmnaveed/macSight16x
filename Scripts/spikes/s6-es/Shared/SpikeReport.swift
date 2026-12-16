// SPDX-License-Identifier: Apache-2.0

import Foundation

extension SpikeState {
    /// The report of everything counted so far. Allocates; called once a minute and at stop, never in the handler.
    ///
    /// Every list in the report is a fresh copy, never the state's own storage: a list shared with a report that is
    /// still being written would be copied by the next count the handler makes into it, under the lock, in the handler.
    func report(_ context: ReportContext) -> S6Report {
        var report = S6Report()
        report.osVersion = context.osVersion
        report.buildStamp = context.buildStamp
        report.written = context.written
        report.clientStarted = context.clientStarted
        report.clients = ClientRole.ordered.map(clientRecord)
        report.kinds = EventKind.ordered.map(kindRecord)
        report.messageVersions = Self.fresh(versionCounts)
        report.lineage = lineage.record
        report.lab = LabRecord(counts: lineage.lab, trees: lineage.lab.trees)
        report.permissionChanges = Self.fresh(permissionChanges.items)
        report.permissionChangeCapacity = UInt64(permissionChanges.capacity)
        report.permissionChangesNotKept = permissionChanges.notKept
        report.startupItems = Self.fresh(startupItems.items)
        report.startupItemCapacity = UInt64(startupItems.capacity)
        report.startupItemsNotKept = startupItems.notKept
        report.fileOpens = fileOpens.cells
        report.minutes = minutes.records
        report.minuteCapacity = UInt64(minutes.capacity)
        report.minutesOverwritten = minutes.overwritten
        report.minuteClockBackwards = minutes.clockBackwards
        report.cost = costSample
        return report
    }

    /// A copy of a list in storage of its own, so that the state's list stays the only one to hold its storage. The
    /// room is made first and each element copied into it, so the copy never takes the list's storage as its own.
    private static func fresh<Element>(_ list: [Element]) -> [Element] {
        var copy: [Element] = []
        copy.reserveCapacity(list.count)
        for element in list {
            copy.append(element)
        }
        return copy
    }
}

/// The report as the bytes of its file, and the file's fixed names. The client writes the bytes to the temporary name
/// beside the report and then renames it over the report, so that a reader never sees half a report; the writing
/// itself is the client's, and is not here.
enum ReportFile {
    static let name = "s6-report.json"
    static let temporaryName = "s6-report.json.partial"
    /// The largest report written. A full report of the standard bounds, every count at its largest, is well under
    /// it (`ReportEncodingTests`).
    static let largestBytes = 16 * 1024 * 1024

    /// Why a report could not be made into bytes.
    enum Failure: Error, Equatable {
        /// The encoder refused it.
        case encodingFailed
        /// Larger than `largestBytes`.
        case tooLarge
    }

    /// The report as JSON, with its keys sorted and a final line break.
    static func bytes(of report: S6Report) throws(Failure) -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(report)
        } catch {
            throw .encodingFailed
        }
        guard data.count < largestBytes else {
            throw .tooLarge
        }
        var bytes = [UInt8](data)
        bytes.append(0x0A)
        return bytes
    }
}
