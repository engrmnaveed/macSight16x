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

/// What reading a process's executable path gave: the bucket the path falls in, or the error.
enum PathRead: Sendable, Equatable {
    case bucket(PathBucket)
    case failed(errno: Int32)
}

/// The two reads the identifier makes of a process, behind a seam so that tests can stand in for the system.
protocol ProcessReading {
    /// When the process started, and its parent.
    func start(of pid: Int32) -> ProcessRead
    /// The bucket of the process's executable path. The path is compared with fixed prefixes and not kept.
    func pathBucket(of pid: Int32) -> PathRead
}

/// The system's answers.
struct LiveProcessReader: ProcessReading {
    func start(of pid: Int32) -> ProcessRead {
        ProcessReader.start(of: pid)
    }

    func pathBucket(of pid: Int32) -> PathRead {
        ProcessReader.pathBucket(of: pid)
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

    /// The bucket of a process's executable path. Off the hot path only: it fills a path buffer.
    static func pathBucket(of pid: Int32) -> PathRead {
        withUnsafeTemporaryAllocation(of: UInt8.self, capacity: pathCapacity) { buffer in
            guard let base = buffer.baseAddress else {
                return .failed(errno: ENOMEM)
            }
            let length = proc_pidpath(pid, base, UInt32(pathCapacity))
            let error = errno
            guard length > 0, Int(length) <= pathCapacity else {
                return .failed(errno: length <= 0 ? error : EIO)
            }
            return .bucket(PathBucket.classify(UnsafeBufferPointer(rebasing: buffer[0 ..< Int(length)])))
        }
    }
}
