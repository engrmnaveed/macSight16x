// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// The report writer of a clean spike for Scripts/check-notify-only: its five file calls, each on its pinned line. The
// method that the seam's protocol names `write` is declared here and called on the sink elsewhere, as a member; both
// are allowed. This file is never built: no target or package includes Scripts/fixtures.

import Darwin

struct ReportFileWriter {
    let folder: [UInt8]

    func write(_ bytes: [UInt8], offset: Int) -> Bool {
        let folderPath = Self.text(folder)
        if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
            return false
        }
        let temporary = Self.text(folder + [0x2F, 0x78])
        let descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            return false
        }
        let count = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        let closed = close(descriptor) == 0
        guard count == bytes.count, closed else {
            return false
        }
        guard rename(temporary, Self.text(ReportLocation.report(in: folder))) == 0 else {
            return false
        }
        return true
    }

    private static func text(_ bytes: [UInt8]) -> [CChar] {
        bytes.map { CChar(bitPattern: $0) } + [0]
    }
}
