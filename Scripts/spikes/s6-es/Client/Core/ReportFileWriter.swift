// SPDX-License-Identifier: Apache-2.0

import Darwin
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

// The one file of the client that touches the file system, and all it does, as root: make the report's folder if it is
// not there; open it as a folder, refusing a link anywhere in its path; check that it is a folder, owned by the
// client's user and writable by no one else; remove a stale temporary file; make the temporary file anew, refusing
// anything already there and never waiting; write the report to it, sync it and close it; and rename it over the report
// within the folder, so that a reader never sees half a report. It reads no file. Each call stands on a line of its
// own, which Scripts/check-notify-only pins. The tests run it on folders of their own, as their own user.

/// Writes the report into `folder`. Every refusal is a fixed case (`ReportWriteOutcome`), which the next report counts.
struct ReportFileWriter: ReportSink {
    /// The report's folder (`ReportLocation`), or `nil` for a build that carries no identifier of the client.
    let folder: [UInt8]?
    /// The user the folder must belong to: root, which the client runs as. The tests give their own.
    let owner: uid_t
    /// The most times one write is tried again after a signal cut it short.
    static let interruptions = 16
    /// Permission bits that would let a group or others write in the folder.
    static let othersMayWrite: mode_t = 0o022

    init(folder: [UInt8]?, owner: uid_t = 0) {
        self.folder = folder
        self.owner = owner
    }

    func write(_ bytes: [UInt8]) -> ReportWriteOutcome {
        guard let folder else {
            return .noFolder
        }
        let folderPath = Self.text(folder)
        if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
            return .folderNotMade
        }
        let directory = open(folderPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard directory >= 0 else {
            return .folderNotOpened
        }
        let outcome = save(bytes, in: directory)
        _ = close(directory)
        return outcome
    }

    /// The steps inside the open folder, `dir`.
    private func save(_ bytes: [UInt8], in dir: Int32) -> ReportWriteOutcome {
        var status = stat()
        guard fstat(dir, &status) == 0, Self.isPrivateFolder(status, owner: owner) else {
            return .folderRefused
        }
        let partial = Self.text(Array(ReportFile.temporaryName.utf8))
        if unlinkat(dir, partial, 0) != 0, errno != ENOENT {
            return .staleNotRemoved
        }
        let descriptor = openat(dir, partial, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            return .notOpened
        }
        let written = Self.writeAll(bytes, to: descriptor)
        let synced = written && fsync(descriptor) == 0
        let closed = close(descriptor) == 0
        guard written, closed else {
            return .notWritten
        }
        guard synced else {
            return .notSynced
        }
        guard renameat(dir, partial, dir, Self.text(Array(ReportFile.name.utf8))) == 0 else {
            return .notRenamed
        }
        return .written
    }

    /// Whether the folder's status is a folder's, of `owner`, that no group and no other user may write in.
    static func isPrivateFolder(_ status: stat, owner: uid_t) -> Bool {
        status.st_mode & S_IFMT == S_IFDIR && status.st_uid == owner && status.st_mode & othersMayWrite == 0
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
