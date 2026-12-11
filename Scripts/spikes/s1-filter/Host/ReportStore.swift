// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Writes the host's report as JSON to its own folder in Application Support. The file's name is fixed text and the
/// time it was saved; nothing observed goes into a name or a path.
enum ReportStore {
    /// Saves the report and gives back the file's name.
    static func save(_ report: HostReport, folderName: String?) throws -> String {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let folderName, PeerRequirement.isIdentifier(folderName)
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        let folder = support.appending(path: folderName, directoryHint: .isDirectory)
            .appending(path: "S1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let name = "s1-report-\(report.saved.wallMs).json"
        try encoder.encode(report).write(to: folder.appending(path: name), options: [.atomic])
        return name
    }
}
