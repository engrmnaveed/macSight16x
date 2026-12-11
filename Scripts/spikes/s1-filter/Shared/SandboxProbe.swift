// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// Where the filter tries to write (question 18). Each is a directory the system names, never one built from
/// anything observed.
enum ProbeLocation: String, ReportEnum {
    /// `FileManager`'s temporary directory.
    case temporary
    /// Application Support in the extension's own container, in a folder named for the extension.
    case containerSupport
    /// The container of the app group the host and the filter share.
    case appGroup
    /// `/Library/Application Support`, in a folder named for the extension.
    case systemSupport
}

/// What writing at one location gave. Error numbers are `errno`, zero for success; the path itself is not kept.
struct SandboxProbeResult: ReportRecord {
    var location: ProbeLocation
    /// The system named a directory to try.
    var available = false
    var directoryErrno: Int32 = 0
    var writeErrno: Int32 = 0
    var readErrno: Int32 = 0
    /// What was read back is what was written.
    var readMatched = false
    var deleteErrno: Int32 = 0
    /// The file kept from an earlier start was there, and still held what was written.
    var keptFoundAtStart = false
    var keptIntactAtStart = false
    var keptWriteErrno: Int32 = 0
    /// For the app group only: its directory's path holds the team's prefix. The path is not reported.
    var pathHasTeamPrefix = false
}

/// The write probe: sixteen fixed bytes, written, read back and deleted, and one file kept to see whether it survives
/// a restart. Runs at the filter's start, off the hot path.
enum SandboxProbe {
    static let content = Array("S1 probe 16 byte".utf8)
    static let transientName = "s1-probe.bin"
    static let keptName = "s1-kept.bin"

    /// Tries one location. `directory` is `nil` when the system named none. `teamPrefix` is checked against the app
    /// group's path and nothing else.
    static func run(_ location: ProbeLocation, directory: URL?, teamPrefix: String? = nil) -> SandboxProbeResult {
        var result = SandboxProbeResult(location: location)
        guard let directory else {
            return result
        }
        result.available = true
        let folder = directory.path(percentEncoded: false)
        if location == .appGroup, let teamPrefix, !teamPrefix.isEmpty {
            result.pathHasTeamPrefix = folder.contains(teamPrefix)
        }
        result.directoryErrno = makeDirectory(folder)
        let transient = directory.appending(path: transientName).path(percentEncoded: false)
        result.writeErrno = write(transient)
        if result.writeErrno == 0 {
            let readBack = read(transient)
            result.readErrno = readBack.errno
            result.readMatched = readBack.bytes == content
            result.deleteErrno = unlink(transient) == 0 ? 0 : errno
        }
        let kept = directory.appending(path: keptName).path(percentEncoded: false)
        let earlier = read(kept)
        result.keptFoundAtStart = earlier.errno == 0
        result.keptIntactAtStart = earlier.errno == 0 && earlier.bytes == content
        if !result.keptIntactAtStart {
            result.keptWriteErrno = write(kept)
        }
        return result
    }

    private static func makeDirectory(_ path: String) -> Int32 {
        if mkdir(path, 0o700) == 0 {
            return 0
        }
        let error = errno
        return error == EEXIST ? 0 : error
    }

    private static func write(_ path: String) -> Int32 {
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            return errno
        }
        defer { close(descriptor) }
        let written = content.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        guard written == content.count else {
            return written < 0 ? errno : EIO
        }
        return 0
    }

    private static func read(_ path: String) -> (bytes: [UInt8], errno: Int32) {
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            return ([], errno)
        }
        defer { close(descriptor) }
        var buffer = [UInt8](repeating: 0, count: content.count + 1)
        let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
        guard count >= 0 else {
            return ([], errno)
        }
        return (Array(buffer[0 ..< count]), 0)
    }
}
