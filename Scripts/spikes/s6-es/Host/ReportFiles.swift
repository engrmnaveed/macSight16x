// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The client's report as the host read it: its bytes, and what they decode to.
struct ClientReport: Sendable {
    let data: Data
    let report: S6Report
}

/// Why the client's report could not be read or saved, with the error's number where there is one.
struct ReportFailure: Error, Equatable {
    let kind: HostEventKind
    var numbers: [Int64] = []
}

/// The only files the host reads and writes for the report: the client's, which it reads, and its own copies.
enum ReportFiles {
    /// The client's report, once it is a regular file no larger than the client ever writes and decodes as a report.
    static func read(clientIdentifier: String) throws(ReportFailure) -> ClientReport {
        try read(
            URL(filePath: "/Library/Application Support", directoryHint: .isDirectory)
                .appending(path: clientIdentifier, directoryHint: .isDirectory)
                .appending(path: ReportFile.name, directoryHint: .notDirectory)
        )
    }

    static func read(_ source: URL) throws(ReportFailure) -> ClientReport {
        let size: Int
        do {
            var source = source
            // A URL keeps the values it was asked for once, and the client writes the file anew every minute.
            source.removeAllCachedResourceValues()
            let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true, let found = values.fileSize else {
                throw ReportFailure(kind: .reportMissing)
            }
            size = found
        } catch let failure as ReportFailure {
            throw failure
        } catch {
            throw ReportFailure(kind: .reportMissing, numbers: [ErrorCodes.code(of: error)])
        }
        guard size <= ReportFile.largestBytes else {
            throw ReportFailure(kind: .reportTooLarge)
        }
        do {
            let data = try Data(contentsOf: source, options: .uncached)
            return try ClientReport(data: data, report: JSONDecoder().decode(S6Report.self, from: data))
        } catch {
            throw ReportFailure(kind: .reportNotDecoded, numbers: [ErrorCodes.code(of: error)])
        }
    }

    /// The host's own folder, `~/Library/Application Support/<prefix>/S6/`.
    static func ownFolder(prefix: String) throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        .appending(path: prefix, directoryHint: .isDirectory)
        .appending(path: "S6", directoryHint: .isDirectory)
    }

    /// Saves the client's report as it was read, and the host's own events beside it, as `s6-report-<stamp>.json` and
    /// `s6-host-<stamp>.json`. Neither is ever written over.
    static func save(_ report: ClientReport?, events: [HostEvent], stamp: Int64, in folder: URL) throws(ReportFailure) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let own = try encoder.encode(events.map(SavedHostEvent.init(_:)))
            try write(own, to: folder.appending(path: "s6-host-\(stamp).json", directoryHint: .notDirectory))
            if let report {
                let copy = folder.appending(path: "s6-report-\(stamp).json", directoryHint: .notDirectory)
                try write(report.data, to: copy)
            }
        } catch {
            throw ReportFailure(kind: .reportNotSaved, numbers: [ErrorCodes.code(of: error)])
        }
    }

    /// Not atomically: Foundation does not take that together with leaving an existing file alone.
    private static func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: .withoutOverwriting)
    }

    /// A moment as the number in a saved file's name: its UTC date and time, `yyyymmddHHMMSS`.
    static func stamp(_ date: Date) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return [parts.month, parts.day, parts.hour, parts.minute, parts.second]
            .reduce(Int64(parts.year ?? 0)) { $0 * 100 + Int64($1 ?? 0) }
    }
}

/// An error as its number, never its message.
enum ErrorCodes {
    static func code(of error: any Error) -> Int64 {
        Int64((error as NSError).code)
    }
}
