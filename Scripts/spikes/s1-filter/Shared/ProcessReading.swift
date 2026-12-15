// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Reading a process from an audit token, with documented calls only: libbsm's `audit_token_to_pid` and
// `audit_token_to_pidversion` (<bsm/libbsm.h>, linked with -lbsm), and libproc's `proc_pidinfo` with
// `PROC_PIDTBSDINFO` and `proc_pidpath` (<libproc.h>, <sys/proc_info.h>). A token's fields are never read by offset.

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

/// What reading a process's executable path gave: the class of the path, or the error.
enum PathRead: Sendable, Equatable {
    case classified(PathClass)
    case failed(errno: Int32)

    /// A path read that fell in a bucket and has no shape.
    static func bucket(_ bucket: PathBucket) -> PathRead {
        .classified(PathClass(bucket: bucket))
    }
}

/// The two reads the identifier makes of a process, behind a seam so that tests can stand in for the system.
protocol ProcessReading {
    /// When the process started, and its parent.
    func start(of pid: Int32) -> ProcessRead
    /// The class of the process's executable path. The path is compared with fixed text and not kept.
    func pathBucket(of pid: Int32) -> PathRead
}

/// The reads the flow-time identifier makes inside `handleNewFlow`, and the clock it times them with, behind a seam so
/// that tests can stand in for the system and for the clock.
protocol FlowTimeReading: ProcessReading {
    /// The class of the process's executable path, read into the buffer given, which is the filter's one path buffer.
    /// Writes nothing but that buffer and keeps nothing of it.
    func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead
    /// Nanoseconds on the clock the hot path times itself with.
    func nanoseconds() -> UInt64
}

/// The system's answers.
struct LiveProcessReader: FlowTimeReading {
    func start(of pid: Int32) -> ProcessRead {
        ProcessReader.start(of: pid)
    }

    func pathBucket(of pid: Int32) -> PathRead {
        ProcessReader.pathBucket(of: pid)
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
    /// When a process started and its parent: one `proc_pidinfo` call, with no allocation.
    static func start(of pid: Int32) -> ProcessRead {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        let error = errno
        guard result == size else {
            return .failed(errno: result <= 0 ? error : EIO)
        }
        return .read(ProcessStart(
            seconds: info.pbi_start_tvsec,
            microseconds: info.pbi_start_tvusec,
            parent: Int32(bitPattern: info.pbi_ppid)
        ))
    }

    /// The most bytes `proc_pidpath` writes (`PROC_PIDPATHINFO_MAXSIZE` in <libproc.h>).
    static let pathCapacity = 4 * Int(MAXPATHLEN)

    /// The class of a process's executable path, for the background pass: it reads into a buffer of its own, made for
    /// the call.
    static func pathBucket(of pid: Int32) -> PathRead {
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: pathCapacity) { buffer in
            pathClass(of: pid, into: buffer)
        }
    }

    /// The class of a process's executable path: one `proc_pidpath` call into the buffer given, whose bytes are then
    /// compared with fixed text in place. `proc_pidpath` writes at most `buffer.count` bytes, and only the bytes it
    /// says it wrote are read. Allocates nothing.
    static func pathClass(of pid: Int32, into buffer: UnsafeMutableBufferPointer<UInt8>) -> PathRead {
        guard let base = buffer.baseAddress, !buffer.isEmpty else {
            return .failed(errno: ENOMEM)
        }
        let length = proc_pidpath(pid, base, UInt32(clamping: buffer.count))
        let error = errno
        guard length > 0, Int(length) <= buffer.count else {
            return .failed(errno: length <= 0 ? error : EIO)
        }
        return .classified(PathClass.of(UnsafeBufferPointer(rebasing: buffer[0 ..< Int(length)])))
    }
}
