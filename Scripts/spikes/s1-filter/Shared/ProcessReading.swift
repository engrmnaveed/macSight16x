// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Reading a process from an audit token, with documented calls only: libbsm's `audit_token_to_pid` and
// `audit_token_to_pidversion` (<bsm/libbsm.h>, linked with -lbsm), which `handleNewFlow` makes, and libproc's
// `proc_pidinfo` with `PROC_PIDTBSDINFO` and `proc_pidpath` (<libproc.h>, <sys/proc_info.h>), which only the background
// reader makes (QueuedReader.swift). A token's fields are never read by offset.

/// Audit tokens, as a flow gives them.
enum AuditTokens {
    /// The process a token names. A token of the wrong size is malformed, and nothing is read from it.
    static func read(_ data: Data?) -> TokenRead {
        guard let data else {
            return .absent
        }
        guard data.count == MemoryLayout<audit_token_t>.size else {
            return .malformed
        }
        var token = audit_token_t()
        withUnsafeMutableBytes(of: &token) { destination in
            _ = data.copyBytes(to: destination)
        }
        return .present(TokenFacts(pid: audit_token_to_pid(token), pidVersion: audit_token_to_pidversion(token)))
    }
}

/// What reading a process's executable path gave: the class of the path, with the program's name for a path in the
/// bucket whose programs are named (`ProgramNames.bucket`), or the error.
enum PathRead: Sendable, Equatable {
    case classified(PathClass, program: ProgramName? = nil)
    case failed(errno: Int32)

    /// A path read that fell in a bucket and has no shape.
    static func bucket(_ bucket: PathBucket) -> PathRead {
        .classified(PathClass(bucket: bucket))
    }
}

/// What one start read gave: the start, and the class of the short name the same call returned.
struct StartRead: Sendable, Equatable {
    var start: ProcessRead
    var name: ShortName
}

/// The reads the background reader makes of a process, and the clock it times them with, behind a seam so that tests
/// can stand in for the system and for the clock. None of them is made in `handleNewFlow`.
protocol ProcessReading: Sendable {
    /// When the process started, and the class of its short name, from one start read.
    func startAndName(of pid: Int32) -> StartRead
    /// The class of the process's executable path, read into the buffer given, which is the filter's one path buffer.
    /// Writes nothing but that buffer and keeps nothing of it.
    func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead
    /// Nanoseconds on the clock `handleNewFlow` times itself with.
    func nanoseconds() -> UInt64
}

/// The system's answers.
struct LiveProcessReader: ProcessReading {
    func startAndName(of pid: Int32) -> StartRead {
        ProcessReader.startAndName(of: pid)
    }

    func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead {
        ProcessReader.pathClass(of: pid, into: buffer)
    }

    func nanoseconds() -> UInt64 {
        uptimeNanoseconds()
    }
}

/// The calls themselves.
enum ProcessReader {
    /// When a process started, and the class of its short name (`pbi_comm`), both from one `proc_pidinfo` call, with
    /// no allocation. The name is compared with fixed text here and goes no further.
    static func startAndName(of pid: Int32) -> StartRead {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        let error = errno
        guard result == size else {
            return StartRead(start: .failed(errno: result <= 0 ? error : EIO), name: .notRead)
        }
        return StartRead(
            start: .read(ProcessStart(seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)),
            name: withUnsafeBytes(of: info.pbi_comm) { ShortName.of($0) }
        )
    }

    /// The most bytes `proc_pidpath` writes (`PROC_PIDPATHINFO_MAXSIZE` in <libproc.h>): 4,096.
    static let pathCapacity = 4 * Int(MAXPATHLEN)

    /// The class of a process's executable path: one `proc_pidpath` call into the buffer given, whose bytes are then
    /// compared with fixed text in place (`classify`). `proc_pidpath` writes at most `buffer.count` bytes. Allocates
    /// nothing. Never called in `handleNewFlow`: the call looks the path up in the file system.
    static func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead {
        guard let base = buffer.baseAddress, !buffer.isEmpty else {
            return .failed(errno: ENOMEM)
        }
        let length = proc_pidpath(pid, base, UInt32(clamping: buffer.count))
        let error = errno
        return classify(buffer, written: length, error: error)
    }

    /// The class of the path a read wrote into `buffer`: only its first `length` bytes, the ones the call says it
    /// wrote (the path's length, without the zero byte that ends it), and only when that is within the buffer. A
    /// length of zero or less is the call's failure, with its `error`; a length beyond the buffer is `EIO`, and nothing
    /// is read. For a path in the bucket whose programs are named (`ProgramNames.bucket`), the program's name too: the
    /// path's last component, cut to a fixed length (`ProgramName`); for any other path, none.
    static func classify(_ buffer: UnsafeMutableBufferPointer<UInt8>, written length: Int32, error: Int32) -> PathRead {
        guard length > 0, Int(length) <= buffer.count else {
            return .failed(errno: length <= 0 ? error : EIO)
        }
        let path = UnsafeBufferPointer(rebasing: buffer[0 ..< Int(length)])
        let found = PathClass.of(path)
        return .classified(found, program: found.bucket == ProgramNames.bucket ? ProgramName.of(path) : nil)
    }
}
