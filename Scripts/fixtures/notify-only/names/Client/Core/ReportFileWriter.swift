// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the report writer may make its file calls on their pinned lines, and no other.
// This file is never built: no target or package includes Scripts/fixtures.

import Darwin

func save(_ bytes: [UInt8], folderPath: [CChar], dir: Int32, partial: [CChar], buffer: inout [UInt8]) -> Bool {
    let written = !bytes.isEmpty
    let owner = uid_t(0)
    if mkdir(folderPath, 0o755) != 0, errno != EEXIST {
        return false
    }
    let directory = open(folderPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
    var status = stat()
    guard fstat(dir, &status) == 0, Self.isPrivateFolder(status, owner: owner) else {
        return false
    }
    if unlinkat(dir, partial, 0) != 0, errno != ENOENT {
        return false
    }
    let descriptor = openat(dir, partial, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o644)
    let count = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
    let back = read(descriptor, &buffer, 16)  // expect: io=read(
    let synced = written && fsync(descriptor) == 0
    let closed = close(descriptor) == 0
    _ = unlink(partial)  // expect: io=unlink
    let again = open(partial, O_RDONLY)  // expect: io=open(
    guard renameat(dir, partial, dir, Self.text(Array(ReportFile.name.utf8))) == 0 else {
        return false
    }
    _ = close(directory)
    return count > 0 && synced && closed && back > 0 && directory >= 0
}
