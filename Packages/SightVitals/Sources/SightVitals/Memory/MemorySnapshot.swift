// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One read of the memory figures in the system's own units, before any formula is applied.
///
/// Field names follow the system's, so each formula in docs/engineering/vitals/memory.md can be traced to a field.
struct MemorySnapshot: Sendable, Equatable {
    /// Page counts from `host_statistics64` with `HOST_VM_INFO64` (`struct vm_statistics64` in
    /// `mach/vm_statistics.h`). Each is a number of pages of `pageSize` bytes.
    struct Pages: Sendable, Equatable {
        /// `free_count`: free pages, speculative pages included (the header says so).
        var freeCount: UInt64
        /// `speculative_count`: free pages holding data read ahead from disk that nobody has used yet.
        var speculativeCount: UInt64
        /// `wire_count`: pages wired down.
        var wireCount: UInt64
        /// `internal_page_count`: anonymous pages.
        var internalPageCount: UInt64
        /// `external_page_count`: file-backed pages.
        var externalPageCount: UInt64
        /// `purgeable_count`: pages an app has marked as purgeable.
        var purgeableCount: UInt64
        /// `compressor_page_count`: pages the compressor uses to hold compressed data.
        var compressorPageCount: UInt64
    }

    /// Swap as `vm.swapusage` reports it (`struct xsw_usage` in `sys/sysctl.h`), in bytes.
    struct Swap: Sendable, Equatable {
        /// `xsu_total`: swap space set up now.
        var total: UInt64
        /// `xsu_used`: swap in use.
        var used: UInt64
    }

    /// The size of a page, in bytes, from `host_page_size`.
    var pageSize: UInt64
    /// The machine's physical memory, in bytes, from `hw.memsize`.
    var physicalMemory: UInt64
    /// The page counts.
    var pages: Pages
    /// Swap, or unknown when `vm.swapusage` did not answer this time.
    var swap: Observed<Swap>
}
