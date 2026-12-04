// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
import Synchronization

/// Makes the system calls for a read of memory and returns what they said, unchanged.
///
/// Every call is declared in a public header: `mach_host_self` and `host_page_size` (`mach/mach_init.h`),
/// `host_statistics64` (`mach/mach_host.h`), and `sysctl` with `CTL_HW`/`HW_MEMSIZE` and `CTL_VM`/`VM_SWAPUSAGE`
/// (`sys/sysctl.h`). None blocks: one read takes microseconds (docs/engineering/vitals/memory.md).
///
/// The kernel keeps one cached answer to `host_statistics64` for all processes and hands it out when the call is
/// made often, by this process or by any other. While another program polls the call, page counts can be up to about
/// a second old. A cached answer is still one consistent set of counts.
final class MemoryReader: Sendable {
    /// The page size and physical memory: neither changes while the Mac runs.
    struct Constants: Sendable, Equatable {
        /// The size of the pages `host_statistics64` counts, in bytes.
        let pageSize: UInt64
        /// The machine's physical memory, in bytes.
        let physicalMemory: UInt64
    }

    /// The host port, taken once for the process, so a read does not add a reference to it each time.
    private static let host = mach_host_self()

    /// The number of 32-bit words `host_statistics64` must fill for every field the source reads: up to and
    /// including `internal_page_count`, which revision 1 of the structure added.
    private static let fieldsRead = MemoryLayout<vm_statistics64>.offset(of: \.internal_page_count).map {
        mach_msg_type_number_t(($0 + MemoryLayout<natural_t>.size) / MemoryLayout<integer_t>.size)
    }

    /// The constants once read; `nil` until a read of them has worked.
    private let known = Mutex<Constants?>(nil)

    /// Reads the page counts and swap, with the constants read the first time. Fails if the page counts or a
    /// constant cannot be read; swap that cannot be read is unknown in the snapshot.
    func snapshot() throws(MemoryReadFailure) -> MemorySnapshot {
        let constants = try constants()
        return try MemorySnapshot(
            pageSize: constants.pageSize,
            physicalMemory: constants.physicalMemory,
            pages: Self.pages(),
            swap: Self.swap()
        )
    }

    /// The page size and physical memory, read from the system the first time they are asked for and kept after.
    func constants() throws(MemoryReadFailure) -> Constants {
        if let constants = known.withLock({ $0 }) {
            return constants
        }
        let constants = try Constants(pageSize: Self.pageSize(), physicalMemory: Self.physicalMemory())
        known.withLock { $0 = constants }
        return constants
    }

    /// The fields the source reads, taken from the structure `host_statistics64` filled.
    static func pages(from stats: vm_statistics64) -> MemorySnapshot.Pages {
        MemorySnapshot.Pages(
            freeCount: UInt64(stats.free_count),
            speculativeCount: UInt64(stats.speculative_count),
            wireCount: UInt64(stats.wire_count),
            internalPageCount: UInt64(stats.internal_page_count),
            externalPageCount: UInt64(stats.external_page_count),
            purgeableCount: UInt64(stats.purgeable_count),
            compressorPageCount: UInt64(stats.compressor_page_count)
        )
    }

    /// The machine's physical memory in bytes, from `hw.memsize`.
    private static func physicalMemory() throws(MemoryReadFailure) -> UInt64 {
        var mib: [Int32] = [CTL_HW, HW_MEMSIZE]
        var bytes: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctl(&mib, u_int(mib.count), &bytes, &size, nil, 0) == 0 else { throw .physicalMemory(errno) }
        guard size == MemoryLayout<UInt64>.size, bytes > 0 else { throw .physicalMemory(0) }
        return bytes
    }

    /// The size of the pages `host_statistics64` counts, in bytes.
    private static func pageSize() throws(MemoryReadFailure) -> UInt64 {
        var size: vm_size_t = 0
        let result = host_page_size(host, &size)
        guard result == KERN_SUCCESS else { throw .pageSize(result) }
        guard size > 0 else { throw .pageSize(0) }
        return UInt64(size)
    }

    private static func pages() throws(MemoryReadFailure) -> MemorySnapshot.Pages {
        guard let fieldsRead else { throw .fieldsMissing }
        var stats = vm_statistics64()
        // The structure's size in 32-bit words, as `HOST_VM_INFO64_COUNT` gives it in C. The kernel lowers it to the
        // number it filled; an older kernel fills fewer of the newer fields.
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        // `host_statistics64` takes the structure as an array of `integer_t`, as the header declares it. The pointer
        // is used only for this call, and `count` keeps the kernel inside the structure.
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { words in
                host_statistics64(host, HOST_VM_INFO64, words, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw .vmStatistics(result) }
        guard count >= fieldsRead else { throw .fieldsMissing }
        return pages(from: stats)
    }

    private static func swap() -> Observed<MemorySnapshot.Swap> {
        var mib: [Int32] = [CTL_VM, VM_SWAPUSAGE]
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctl(&mib, u_int(mib.count), &usage, &size, nil, 0) == 0, size == MemoryLayout<xsw_usage>.size
        else { return .unknown(.notReported) }
        return .known(MemorySnapshot.Swap(total: usage.xsu_total, used: usage.xsu_used))
    }
}
