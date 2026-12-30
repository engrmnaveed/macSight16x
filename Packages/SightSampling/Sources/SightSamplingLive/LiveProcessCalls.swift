// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightSampling

/// The process reader's system calls on this Mac, through documented interfaces only, needing no privilege:
/// - `proc_listpids` (`PROC_ALL_PIDS`), `proc_listchildpids`, `proc_pidpath` and `proc_pidinfo` with
///   `PROC_PIDTBSDINFO` (`struct proc_bsdinfo`, the person's processes only), `PROC_PIDT_SHORTBSDINFO`
///   (`struct proc_bsdshortinfo`) and `PROC_PIDVNODEPATHINFO` (`struct proc_vnodepathinfo`), declared in
///   `<libproc.h>` and `<sys/proc_info.h>`;
/// - `proc_pid_rusage` (`RUSAGE_INFO_V0`, the person's processes only), declared in `<libproc.h>` and
///   `<sys/resource.h>`, for the identifier of the program that runs (`ri_uuid`) and nothing else;
/// - `sysctl` with `KERN_PROC_PID` (`struct kinfo_proc`, whose `p_stat` and `p_flag` are described in `<sys/proc.h>`)
///   and `KERN_MAXPROC`, sysctl(3) and `<sys/sysctl.h>`, only through `KernelValue`, which names the two.
///
/// A structure is taken only when the call returns exactly its size. Nothing here asks for a process's arguments or
/// environment, and nothing is logged.
struct LiveProcessCalls: ProcessCalls {
    /// Room for this many pids beyond the system's limit on processes, or beyond what the list took a moment before.
    static let headroom = 64

    /// The most bytes `proc_pidpath` writes (`PROC_PIDPATHINFO_MAXSIZE` in `<libproc.h>`).
    static let pathCapacity = 4 * Int(MAXPATHLEN)

    func readerPID() -> Int32 {
        getpid()
    }

    /// The list is read into room for the system's limit on processes (`KERN_MAXPROC`), so it cannot be cut while
    /// that limit holds.
    func processIDs() -> Result<PIDList, ReadFailure> {
        Self.listing(limit: Self.maximumProcesses()) { buffer in
            errno = 0
            // The call writes into `buffer`, at most its byte count, and returns how many bytes it wrote; given no
            // buffer, it returns about how many it would.
            let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(clamping: buffer.count))
            return bytes >= 0 ? .success(Int(bytes)) : .failure(Self.failure(errno))
        }
    }

    /// The list, from `list`, a call that writes pids into the bytes it is given and says how many bytes it wrote.
    /// The room is the system's limit on processes or what the list took a moment before (`list` given no bytes),
    /// whichever is more, and `headroom` more. A list that fills its room is read once more with twice the room, and
    /// one that fills that too is given as cut: a list that fills its room is never whole.
    static func listing(
        limit: Int?,
        list: (UnsafeMutableRawBufferPointer) -> Result<Int, ReadFailure>
    ) -> Result<PIDList, ReadFailure> {
        let stride = MemoryLayout<Int32>.stride
        let estimate: Int
        switch list(UnsafeMutableRawBufferPointer(start: nil, count: 0)) {
        case let .success(bytes): estimate = bytes
        case let .failure(failure): return .failure(failure)
        }
        var capacity = max(limit ?? 0, estimate / stride) + headroom
        for attempt in 0 ..< 2 {
            var pids = [Int32](repeating: 0, count: capacity)
            let bytes: Int
            // The call writes into the array's own storage, at most its byte count.
            switch pids.withUnsafeMutableBytes({ list($0) }) {
            case let .success(written): bytes = written
            case let .failure(failure): return .failure(failure)
            }
            let count = min(max(bytes, 0) / stride, capacity)
            if count < capacity || attempt == 1 {
                return .success(PIDList(pids: Array(pids.prefix(count)), isComplete: count < capacity))
            }
            capacity *= 2
        }
        return .failure(.notSupported)
    }

    /// The long record (`PROC_PIDTBSDINFO`, about 0.3 µs), which the system gives for the person's own processes, or
    /// else the kernel's record through `sysctl` (`KERN_PROC_PID`, about 10 µs), which it gives for every account's.
    /// Both give the same start time for a process both can read.
    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        switch longRecord(of: pid) {
        case let .success(info):
            .success(KernelProcessRecord(
                key: ProcessKey(
                    pid: Int32(bitPattern: info.pbi_pid),
                    startSeconds: Int64(clamping: info.pbi_start_tvsec),
                    microseconds: Int32(clamping: info.pbi_start_tvusec)
                ),
                parentPID: Int32(bitPattern: info.pbi_ppid),
                ownerUserID: info.pbi_uid,
                name: Self.bytes(of: info.pbi_comm),
                hasExited: Self.hasExited(status: info.pbi_status, flags: info.pbi_flags)
            ))
        case .failure(.refused):
            kernelRecord(of: pid)
        case let .failure(failure):
            .failure(failure)
        }
    }

    /// The long record again where the system gives it, with the start time, or else the short record
    /// (`PROC_PIDT_SHORTBSDINFO`, about 0.2 µs), which it gives for every account's processes, without one.
    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        switch longRecord(of: pid) {
        case let .success(info):
            .success(ProcessRecheck(
                startMicroseconds: ProcessKey(
                    pid: pid,
                    startSeconds: Int64(clamping: info.pbi_start_tvsec),
                    microseconds: Int32(clamping: info.pbi_start_tvusec)
                ).startMicroseconds,
                parentPID: Int32(bitPattern: info.pbi_ppid),
                ownerUserID: info.pbi_uid,
                name: Self.bytes(of: info.pbi_comm),
                hasExited: Self.hasExited(status: info.pbi_status, flags: info.pbi_flags)
            ))
        case .failure(.refused):
            shortRecord(of: pid)
        case let .failure(failure):
            .failure(failure)
        }
    }

    /// The short record (`PROC_PIDT_SHORTBSDINFO`, about 0.2 µs), which the system gives for every account's
    /// processes, with no start time.
    func shortRecord(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        errno = 0
        let filled = proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size)
        guard filled == size else { return .failure(filled > 0 ? .notSupported : Self.failure(errno)) }
        guard Int32(bitPattern: info.pbsi_pid) == pid else { return .failure(.notSupported) }
        return .success(ProcessRecheck(
            startMicroseconds: nil,
            parentPID: Int32(bitPattern: info.pbsi_ppid),
            ownerUserID: info.pbsi_uid,
            name: Self.bytes(of: info.pbsi_comm),
            hasExited: Self.hasExited(status: info.pbsi_status, flags: info.pbsi_flags)
        ))
    }

    /// `PROC_PIDTBSDINFO`: refused (`EPERM`) for another account's process.
    func longRecord(of pid: Int32) -> Result<proc_bsdinfo, ReadFailure> {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        errno = 0
        let filled = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard filled == size else { return .failure(filled > 0 ? .notSupported : Self.failure(errno)) }
        return .success(info)
    }

    /// The kernel's record through `sysctl`, for any account's process.
    func kernelRecord(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        var info = kinfo_proc()
        let size: Int
        // The call writes into `info`'s own storage, at most its size.
        switch withUnsafeMutableBytes(of: &info, { KernelValue.process(pid).read(into: $0) }) {
        case let .success(written): size = written
        case let .failure(failure): return .failure(Self.failure(failure.code))
        }
        // With no process on the pid, the call succeeds and writes nothing.
        guard size != 0 else { return .failure(.gone) }
        guard size == MemoryLayout<kinfo_proc>.size else { return .failure(.notSupported) }
        let start = info.kp_proc.p_un.__p_starttime
        let isZombie = Int32(info.kp_proc.p_stat) == SZOMB
        let isExiting = info.kp_proc.p_flag & P_WEXIT != 0
        return .success(KernelProcessRecord(
            key: ProcessKey(pid: info.kp_proc.p_pid, startSeconds: Int64(start.tv_sec), microseconds: start.tv_usec),
            parentPID: info.kp_eproc.e_ppid,
            ownerUserID: info.kp_eproc.e_ucred.cr_uid,
            name: Self.bytes(of: info.kp_proc.p_comm),
            hasExited: isZombie || isExiting
        ))
    }

    /// The bytes of a fixed-size short-name field, up to its first zero and at most `ObservedText.shortNameLimit`.
    /// The read stays inside the field.
    static func bytes(of field: some Any) -> [UInt8] {
        withUnsafeBytes(of: field) { bytes in
            Array(bytes.prefix { $0 != 0 }.prefix(ObservedText.shortNameLimit))
        }
    }

    /// Whether a record says the process has exited: a zombie (`SZOMB` in `<sys/proc.h>`), or working its way out
    /// (`PROC_FLAG_INEXIT` in `<sys/proc_info.h>`).
    static func hasExited(status: UInt32, flags: UInt32) -> Bool {
        status == UInt32(SZOMB) || flags & UInt32(PROC_FLAG_INEXIT) != 0
    }

    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        var buffer = [UInt8](repeating: 0, count: Self.pathCapacity)
        errno = 0
        // The call writes into the array's own storage, at most the byte count passed with it, and returns how many.
        let length = buffer.withUnsafeMutableBytes { bytes in
            proc_pidpath(pid, bytes.baseAddress, UInt32(bytes.count))
        }
        guard length > 0 else { return .failure(Self.failure(errno)) }
        return .success(Array(buffer.prefix(min(Int(length), Self.pathCapacity))))
    }

    /// The smallest flavor of the resource record, of which only the identifier is taken. Called back to back it takes
    /// about 0.4 µs, but spread out, as a look's calls are, about 1.4 µs, and more with each thread the process has
    /// (6 µs with 40): what a whole scan pays is in architecture §16.9.
    func programIdentifier(of pid: Int32) -> Result<UUID, ReadFailure> {
        var info = rusage_info_v0()
        errno = 0
        // The call writes into `info`'s own storage, at most the size of the flavor it is given.
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) }
        }
        guard status == 0 else { return .failure(Self.failure(errno)) }
        return .success(UUID(uuid: info.ri_uuid))
    }

    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        errno = 0
        let filled = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size)
        guard filled == size else { return .failure(filled > 0 ? .notSupported : Self.failure(errno)) }
        // The path is a fixed array of `MAXPATHLEN` bytes; the read stays inside it and stops at its first zero.
        return .success(withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in Array(bytes.prefix { $0 != 0 }) })
    }

    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure> {
        // `proc_listchildpids` returns how many pids it wrote. A full buffer may have been cut: read again with room
        // for the system's limit on processes.
        for capacity in [256, max(Self.maximumProcesses() ?? 0, 4096) + Self.headroom] {
            var pids = [Int32](repeating: 0, count: capacity)
            errno = 0
            // The call writes into the array's own storage, at most the byte count passed with it.
            let count = pids.withUnsafeMutableBytes { buffer in
                proc_listchildpids(pid, buffer.baseAddress, Int32(clamping: buffer.count))
            }
            guard count >= 0 else { return .failure(Self.failure(errno)) }
            if Int(count) < capacity {
                return .success(Array(pids.prefix(Int(count))))
            }
        }
        return .failure(.notSupported)
    }

    /// The system's limit on processes (`KERN_MAXPROC`), or `nil` if it cannot be read.
    static func maximumProcesses() -> Int? {
        var limit: Int32 = 0
        // The call writes into `limit`'s own storage, at most its size.
        let read = withUnsafeMutableBytes(of: &limit) { KernelValue.maximumProcesses.read(into: $0) }
        guard read == .success(MemoryLayout<Int32>.size), limit > 0 else { return nil }
        return Int(limit)
    }

    /// What an error number says: refused (`EPERM`, `EACCES`), gone (`ESRCH`), or not supported (anything else).
    static func failure(_ code: Int32) -> ReadFailure {
        switch code {
        case EPERM, EACCES: .refused
        case ESRCH: .gone
        default: .notSupported
        }
    }
}
