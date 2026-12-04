// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns one memory snapshot and the latest pressure level into readings. Pure: it reads nothing and keeps nothing.
///
/// The formulas are those of docs/engineering/vitals/memory.md, page counter by page counter, with `p` the page size:
///
/// - used = physical memory − (`free_count` − `speculative_count` + `external_page_count`) × p
/// - app = (`internal_page_count` − `purgeable_count`) × p
/// - wired = `wire_count` × p
/// - compressed = `compressor_page_count` × p
/// - cached = (`external_page_count` + `purgeable_count`) × p
/// - free = (`free_count` − `speculative_count`) × p
/// - used share = used ÷ physical memory
///
/// Memory needs no previous snapshot and no elapsed time: every figure is a level, not a rate. A figure whose formula
/// would go below zero or overflow is `.unknown(.notReported)`, never clamped.
enum MemoryFormulas {
    /// The reading of every metric in `MemoryMetric`.
    static func readings(from snapshot: MemorySnapshot, pressure: Observed<MemoryPressure>) -> MetricReadings {
        let pageSize = snapshot.pageSize
        let pages = snapshot.pages

        func bytes(_ count: UInt64?) -> UInt64? {
            guard let count else { return nil }
            let (product, overflow) = count.multipliedReportingOverflow(by: pageSize)
            return overflow ? nil : product
        }
        func observed(_ value: UInt64?) -> Observed<Double> {
            value.map { .known(Double($0)) } ?? .unknown(.notReported)
        }

        // Speculative pages are inside both `free_count` and `external_page_count`; they leave free pages here, so
        // used takes them out once.
        let freePages = difference(pages.freeCount, pages.speculativeCount)
        let notUsed = bytes(freePages.flatMap { sum($0, pages.externalPageCount) })
        let used = notUsed.flatMap { difference(snapshot.physicalMemory, $0) }
        let share: Observed<Double> = if let used, snapshot.physicalMemory > 0 {
            .known(Double(used) / Double(snapshot.physicalMemory))
        } else {
            .unknown(.notReported)
        }

        return [
            MetricID(MemoryMetric.used): observed(used),
            MetricID(MemoryMetric.app): observed(bytes(difference(pages.internalPageCount, pages.purgeableCount))),
            MetricID(MemoryMetric.wired): observed(bytes(pages.wireCount)),
            MetricID(MemoryMetric.compressed): observed(bytes(pages.compressorPageCount)),
            MetricID(MemoryMetric.cached): observed(bytes(sum(pages.externalPageCount, pages.purgeableCount))),
            MetricID(MemoryMetric.free): observed(bytes(freePages)),
            MetricID(MemoryMetric.usedShare): share,
            MetricID(MemoryMetric.swapUsed): snapshot.swap.map { Double($0.used) },
            MetricID(MemoryMetric.swapTotal): snapshot.swap.map { Double($0.total) },
            MetricID(MemoryMetric.pressure): pressure.map { Double($0.rawValue) },
        ]
    }

    /// `minuend − subtrahend`, or `nil` when that would be below zero.
    private static func difference(_ minuend: UInt64, _ subtrahend: UInt64) -> UInt64? {
        minuend >= subtrahend ? minuend - subtrahend : nil
    }

    /// `first + second`, or `nil` when that would overflow.
    private static func sum(_ first: UInt64, _ second: UInt64) -> UInt64? {
        let (total, overflow) = first.addingReportingOverflow(second)
        return overflow ? nil : total
    }
}
