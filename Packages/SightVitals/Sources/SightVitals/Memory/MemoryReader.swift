// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore

/// Makes the system calls for one read of memory and returns what they said, unchanged.
///
/// Every call is declared in a public header: `host_statistics64` and `host_page_size` (`mach/mach_host.h`), and
/// `sysctl` with `CTL_HW`/`HW_MEMSIZE` and `CTL_VM`/`VM_SWAPUSAGE` (`sys/sysctl.h`). None blocks: one read takes
/// microseconds (docs/engineering/vitals/memory.md).
///
/// The kernel answers `host_statistics64` from a cache once a process has called it more than a few times in a
/// second, so page counts are fresh at the sampler's rates (one read a second at most) and not when read in a loop.
enum MemoryReader {
    /// The host port, taken once for the process, so a read does not add a reference to it each time.
    private static let host = mach_host_self()

    /// The number of 32-bit words `host_statistics64` must fill for every field the source reads: up to and
    /// including `internal_page_count`, which revision 1 of the structure added.
    private static let fieldsRead = MemoryLayout<vm_statistics64>.offset(of: \.internal_page_count).map {
        mach_msg_type_number_t(($0 + MemoryLayout<natural_t>.size) / MemoryLayout<integer_t>.size)
    }

    /// Reads every figure once. Fails if the page counts, the page size or the physical memory cannot be read;
    /// swap that cannot be read is unknown in the snapshot.
    static func snapshot() throws(MemoryReadFailure) -> MemorySnapshot {
        try MemorySnapshot(
            pageSize: pageSize(),
            physicalMemory: physicalMemory(),
            pages: pages(),
            swap: swap()
        )
    }

    /// The machine's physical memory in bytes, from `hw.memsize`.
    static func physicalMemory() throws(MemoryReadFailure) -> UInt64 {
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
        guard let fieldsRead else { throw .vmStatistics(0) }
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
        guard count >= fieldsRead else { throw .vmStatistics(0) }
        return MemorySnapshot.Pages(
            freeCount: UInt64(stats.free_count),
            speculativeCount: UInt64(stats.speculative_count),
            wireCount: UInt64(stats.wire_count),
            internalPageCount: UInt64(stats.internal_page_count),
            externalPageCount: UInt64(stats.external_page_count),
            purgeableCount: UInt64(stats.purgeable_count),
            compressorPageCount: UInt64(stats.compressor_page_count)
        )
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
