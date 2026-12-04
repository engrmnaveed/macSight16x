// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// The system calls of one pass, made through `libproc` (`<libproc.h>`, `<sys/proc_info.h>`, `<sys/resource.h>`).
///
/// Every call is documented in those public headers and takes about a microsecond. An ordinary process may read its
/// own account's processes; for root's and the system accounts', `proc_pidinfo` and `proc_pid_rusage` refuse with
/// `EPERM` (docs/engineering/vitals/processes.md §2).
struct LibprocSystem: ProcessSystem {
    /// Mach time units to nanoseconds, for CPU times. `nil` makes every usage read fail.
    let timebase: MachTimebase?

    init(timebase: MachTimebase? = .current) {
        self.timebase = timebase
    }

    func processIDs() -> [Int32]? {
        Self.list(type: UInt32(PROC_ALL_PIDS), info: 0)
    }

    func processIDs(ofUser user: uid_t) -> [Int32]? {
        Self.list(type: UInt32(PROC_UID_ONLY), info: user)
    }

    func identity(of pid: Int32) -> ProcessLookup<ProcessIdentity> {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return Self.failure(errno) }
        let key = ProcessKey(
            pid: pid,
            startSeconds: Int64(clamping: info.pbi_start_tvsec),
            microseconds: Int32(clamping: info.pbi_start_tvusec)
        )
        // The longer name first, and the 16-byte one when it is empty or not text.
        let name = [Self.text(of: info.pbi_name), Self.text(of: info.pbi_comm)].lazy.compactMap(\.self)
            .first { !$0.isEmpty }
        return .found(ProcessIdentity(
            key: key,
            name: name.map { .known($0) } ?? .unknown(.notReported),
            isZombie: info.pbi_status == UInt32(SZOMB)
        ))
    }

    func usage(of pid: Int32) -> ProcessLookup<ProcessResourceUsage> {
        guard let timebase else { return .failed }
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        guard result == 0 else { return Self.failure(errno) }
        return .found(ProcessResourceUsage(
            cpuTime: timebase.nanoseconds(info.ri_user_time) &+ timebase.nanoseconds(info.ri_system_time),
            footprint: info.ri_phys_footprint,
            diskRead: info.ri_diskio_bytesread,
            diskWritten: info.ri_diskio_byteswritten,
            energy: info.ri_energy_nj,
            started: info.ri_proc_start_abstime,
            hasExited: info.ri_proc_exit_abstime != 0,
            executable: UUID(uuid: info.ri_uuid)
        ))
    }

    func executablePath(of pid: Int32) -> ProcessLookup<String> {
        var buffer = [UInt8](repeating: 0, count: Self.pathCapacity)
        let length = buffer.withUnsafeMutableBytes { bytes in
            proc_pidpath(pid, bytes.baseAddress, UInt32(bytes.count))
        }
        guard length > 0 else { return Self.failure(errno) }
        // A path that is not text is not given: it would be shown wrong, and the next pass asks again.
        guard let path = String(validating: buffer.prefix(Int(length)), as: UTF8.self) else { return .failed }
        return .found(path)
    }

    func coreTicks() -> [CPUTicks]? {
        CPUReader.coreTicks()
    }

    /// The pids `proc_listpids` gives for a type of list. With no buffer it says how many bytes the list takes now; it
    /// is asked again with more room when the list filled the buffer, since a full buffer may mean pids were left out.
    private static func list(type: UInt32, info: UInt32) -> [Int32]? {
        let estimate = proc_listpids(type, info, nil, 0)
        guard estimate > 0 else { return nil }
        var capacity = Int(estimate) / MemoryLayout<Int32>.stride + 64
        for _ in 0 ..< 3 {
            var pids = [Int32](repeating: 0, count: capacity)
            let bytes = pids.withUnsafeMutableBytes { buffer in
                proc_listpids(type, info, buffer.baseAddress, Int32(clamping: buffer.count))
            }
            guard bytes >= 0 else { return nil }
            let count = Int(bytes) / MemoryLayout<Int32>.stride
            if count < capacity {
                return Array(pids.prefix(count))
            }
            capacity *= 2
        }
        return nil
    }

    /// `PROC_PIDPATHINFO_MAXSIZE` in `<libproc.h>`.
    private static let pathCapacity = 4 * Int(MAXPATHLEN)

    /// What an error number says about the process.
    private static func failure<Value>(_ code: Int32) -> ProcessLookup<Value> {
        switch code {
        case EPERM: .refused
        case ESRCH: .gone
        default: .failed
        }
    }

    /// A fixed-size C string field as text, up to its first zero byte, or `nil` when it is not text.
    private static func text(of field: some Any) -> String? {
        withUnsafeBytes(of: field) { bytes in
            UTF8Text.decode(bytes.prefix { $0 != 0 })
        }
    }
}
