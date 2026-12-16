// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The report writer of a clean spike for Scripts/check-notify-only: its file calls, each on its pinned line. The
// method that the seam's protocol names `write` is declared here and called on the sink elsewhere, as a member; both
// are allowed. This file is never built: no target or package includes Scripts/fixtures.

import Darwin

struct ReportFileWriter {
    let folder: [UInt8]
    let owner: uid_t

    func write(_ bytes: [UInt8], offset: Int, written: Bool) -> Bool {
        let folderPath = Self.text(folder)
        if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
            return false
        }
        let directory = open(folderPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        let saved = save(bytes, in: directory, offset: offset, written: written)
        _ = close(directory)
        return saved
    }

    private func save(_ bytes: [UInt8], in dir: Int32, offset: Int, written: Bool) -> Bool {
        var status = stat()
        guard fstat(dir, &status) == 0, Self.isPrivateFolder(status, owner: owner) else {
            return false
        }
        let partial = Self.text([0x78])
        if unlinkat(dir, partial, 0) != 0, errno != ENOENT {
            return false
        }
        let descriptor = openat(dir, partial, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o644)
        let count = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        let synced = written && fsync(descriptor) == 0
        let closed = close(descriptor) == 0
        guard count == bytes.count, synced, closed else {
            return false
        }
        guard renameat(dir, partial, dir, Self.text(Array(ReportFile.name.utf8))) == 0 else {
            return false
        }
        return true
    }

    private static func isPrivateFolder(_ status: stat, owner: uid_t) -> Bool {
        status.st_uid == owner
    }

    private static func text(_ bytes: [UInt8]) -> [CChar] {
        bytes.map { CChar(bitPattern: $0) } + [0]
    }
}
