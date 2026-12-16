// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the report writer may make its five file calls on their pinned lines, and no other.
// This file is never built: no target or package includes Scripts/fixtures.

import Darwin

func save(_ bytes: [UInt8], folderPath: [CChar], temporary: [CChar], folder: [UInt8], buffer: inout [UInt8]) -> Bool {
    if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
        return false
    }
    let descriptor = open(temporary, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
    let count = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
    let back = read(descriptor, &buffer, 16)  // expect: io
    let closed = close(descriptor) == 0
    _ = unlink(temporary)  // expect: io
    let again = open(temporary, O_RDONLY)  // expect: io
    guard rename(temporary, Self.text(ReportLocation.report(in: folder))) == 0 else {
        return false
    }
    return count > 0 && closed && back > 0
}
