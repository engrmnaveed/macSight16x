// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals

/// Made-up snapshots for the memory tests: a Mac with 16 GB of physical memory and 16 KB pages. No figure comes from
/// a real machine.
enum MemoryFixtures {
    static let pageSize: UInt64 = 16384
    /// 16 GB, which is 1,048,576 pages of 16 KB.
    static let physicalMemory: UInt64 = 17_179_869_184
    static let physicalPages: UInt64 = 1_048_576

    static let pages = MemorySnapshot.Pages(
        freeCount: 20000,
        speculativeCount: 1000,
        wireCount: 100_000,
        internalPageCount: 500_000,
        externalPageCount: 300_000,
        purgeableCount: 10000,
        compressorPageCount: 50000
    )

    static let swap = MemorySnapshot.Swap(total: 2_147_483_648, used: 805_306_368)

    /// A typical read: every call answered.
    static let typical = MemorySnapshot(
        pageSize: pageSize,
        physicalMemory: physicalMemory,
        pages: pages,
        swap: .known(swap)
    )

    /// The typical read with its page counts changed.
    static func with(_ change: (inout MemorySnapshot.Pages) -> Void) -> MemorySnapshot {
        var snapshot = typical
        change(&snapshot.pages)
        return snapshot
    }

    /// The typical read with swap that did not answer.
    static var swapMissing: MemorySnapshot {
        var snapshot = typical
        snapshot.swap = .unknown(.notReported)
        return snapshot
    }

    /// Bytes in a number of pages of the fixture's size, as a reading.
    static func bytes(pages count: UInt64) -> Observed<Double> {
        .known(Double(count * pageSize))
    }

    /// The capabilities the memory source reports when it can read.
    static let capabilities = SourceCapabilities(coverage: MemorySource.coverage)
}
