// SPDX-License-Identifier: Apache-2.0

import Darwin
#if SWIFT_PACKAGE
    @testable import S6Client
    @testable import S6Shared
#endif

// The one file of the client that touches the file system, and all it does: make the report's folder if it is not
// there, write the report to its temporary sibling, and rename that over the report, so that a reader never sees half
// a report. It opens no other file, reads none, and inspects or deletes none. Nothing in the package's tests links it.

/// Writes the report to `ReportLocation`.
struct ReportFileWriter: ReportSink {
    /// The report's folder, or `nil` for a build that carries no identifier of the client.
    let folder: [UInt8]?
    /// The most times one write is tried again after a signal cut it short.
    static let interruptions = 16

    func write(_ bytes: [UInt8]) -> ReportWriteOutcome {
        guard let folder else {
            return .noFolder
        }
        let folderPath = Self.text(folder)
        if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
            return .folderNotMade
        }
        let temporary = Self.text(ReportLocation.temporary(in: folder))
        let descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            return .notOpened
        }
        let written = Self.writeAll(bytes, to: descriptor)
        let closed = close(descriptor) == 0
        guard written, closed else {
            return .notWritten
        }
        guard rename(temporary, Self.text(ReportLocation.report(in: folder))) == 0 else {
            return .notRenamed
        }
        return .written
    }

    private static func writeAll(_ bytes: [UInt8], to descriptor: Int32) -> Bool {
        var offset = 0
        var interrupted = 0
        while offset < bytes.count {
            let count = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count > 0 {
                offset += count
            } else if count < 0, errno == EINTR, interrupted < interruptions {
                interrupted += 1
            } else {
                return false
            }
        }
        return true
    }

    /// The bytes as a C string. Every path here is fixed text and the build's identifier, which hold no zero byte.
    private static func text(_ bytes: [UInt8]) -> [CChar] {
        bytes.map { CChar(bitPattern: $0) } + [0]
    }
}
