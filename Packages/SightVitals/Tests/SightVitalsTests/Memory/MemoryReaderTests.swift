// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import SightVitals
import Testing

struct MemoryReaderTests {
    /// A structure as `host_statistics64` fills it, with a different number in every 32-bit word, and the fields the
    /// source reads set to numbers of their own.
    static var filled: vm_statistics64 {
        var stats = vm_statistics64()
        withUnsafeMutableBytes(of: &stats) { bytes in
            let words = bytes.count / MemoryLayout<UInt32>.size
            for word in 0 ..< words {
                bytes.storeBytes(of: UInt32(1000 + word), toByteOffset: word * 4, as: UInt32.self)
            }
        }
        stats.free_count = 11
        stats.speculative_count = 12
        stats.wire_count = 13
        stats.internal_page_count = 14
        stats.external_page_count = 15
        stats.purgeable_count = 16
        stats.compressor_page_count = 17
        stats.active_count = 21
        stats.inactive_count = 22
        stats.throttled_count = 23
        return stats
    }

    @Test func `each count comes from its own field of the structure`() {
        let pages = MemoryReader.pages(from: Self.filled)
        #expect(pages.freeCount == 11)
        #expect(pages.speculativeCount == 12)
        #expect(pages.wireCount == 13)
        #expect(pages.internalPageCount == 14)
        #expect(pages.externalPageCount == 15)
        #expect(pages.purgeableCount == 16)
        #expect(pages.compressorPageCount == 17)
    }

    @Test func `the largest counts the kernel can give are kept whole`() {
        var stats = Self.filled
        stats.free_count = natural_t.max
        stats.compressor_page_count = natural_t.max
        let pages = MemoryReader.pages(from: stats)
        #expect(pages.freeCount == UInt64(natural_t.max))
        #expect(pages.compressorPageCount == UInt64(natural_t.max))
    }
}
