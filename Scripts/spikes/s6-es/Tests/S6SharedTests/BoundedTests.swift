// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The histogram, the bounded lists, the file-open grid and the minute ring: fixed in size, whatever is put in them.
struct BoundedTests {
    @Test(arguments: [
        (UInt64(0), 0), (1, 1), (2, 2), (3, 2), (4, 3), (1023, 10), (1024, 11), (UInt64(1) << 62, 63), (.max, 63),
    ] as [(UInt64, Int)])
    func `a value falls in the bucket of its power of two`(value: UInt64, bucket: Int) {
        #expect(Log2Histogram.bucket(of: value) == bucket)
        #expect(value <= Log2Histogram.upperBound(of: bucket))
    }

    @Test func `quantiles are read as the top of their bucket, and never above the largest value`() {
        var histogram = Log2Histogram()
        for value in 1 ... 1000 {
            histogram.record(UInt64(value))
        }
        #expect(histogram.recorded == 1000)
        #expect(histogram.largest == 1000)
        #expect(histogram.quantile(0.5) == 511)
        #expect(histogram.quantile(0.99) == 1000)
        let record = histogram.record
        #expect(record.log2Counts.count == Log2Histogram.bucketCount)
        #expect(record.log2Counts.reduce(0, +) == 1000)
        #expect(Log2Histogram().quantile(0.99) == 0)
    }

    @Test func `the spike's bounds are 16,384 processes, 1,440 minutes, 512 and 128 records`() {
        let state = SpikeState()
        #expect(state.lineage.table.capacity == 16384)
        #expect(state.minutes.capacity == 1440)
        #expect(state.permissionChanges.capacity == 512)
        #expect(state.startupItems.capacity == 128)
    }

    @Test func `a bounded list keeps items up to its capacity and counts the rest`() {
        var log = BoundedLog<UInt64>(capacity: 3)
        let kept = (0 ..< 5).map { log.append(UInt64($0)) }
        #expect(kept == [true, true, true, false, false])
        #expect(log.items == [0, 1, 2])
        #expect(log.notKept == 2)
        var none = BoundedLog<UInt64>(capacity: -1)
        let keptNone = none.append(1)
        #expect(!keptNone)
        #expect(none.capacity == 0 && none.notKept == 1)
    }

    @Test func `permission changes and startup items past their bounds are counted, not kept`() {
        var state = SpikeState()
        for _ in 0 ..< 600 {
            state.notePermissionChange(PermissionChangeRecord())
        }
        for _ in 0 ..< 130 {
            state.noteStartupItem(StartupItemRecord())
        }
        let report = state.report(ReportContext())
        #expect(report.permissionChanges.count == 512)
        #expect(report.permissionChangesNotKept == 88)
        #expect(report.startupItems.count == 128)
        #expect(report.startupItemsNotKept == 2)
    }

    @Test func `the file-open grid counts each cell apart and reports only those that are not zero`() {
        var grid = FileOpenGrid()
        grid.add(target: .decoys, access: .read, opener: .ourLab)
        grid.add(target: .decoys, access: .read, opener: .ourLab)
        grid.add(target: .tooLong, access: .neither, opener: .absent)
        #expect(grid.opens(target: .decoys, access: .read, opener: .ourLab) == 2)
        #expect(grid.opens(target: .decoys, access: .write, opener: .ourLab) == 0)
        #expect(grid.cells == [
            FileOpenCell(target: .decoys, access: .read, opener: .ourLab, opens: 2),
            FileOpenCell(target: .tooLong, access: .neither, opener: .absent, opens: 1),
        ])
    }

    @Test func `one row per minute, and no row for a minute with nothing in it`() {
        var ring = MinuteRing(capacity: 10)
        for minute in [UInt64(0), 0, 1, 5, 5, 5] {
            ring.withRow(at: minute) { $0.events.add(1, to: .fork) }
        }
        #expect(ring.records.map(\.minute) == [0, 1, 5])
        #expect(ring.records.map(\.events.fork) == [2, 1, 3])
        #expect(ring.overwritten == 0)
    }

    @Test func `a full ring writes over its oldest rows, counts them, and keeps the order`() {
        var ring = MinuteRing(capacity: 4)
        for minute in UInt64(0) ..< 10 {
            ring.withRow(at: minute) { $0.events.add(minute, to: .processStart) }
        }
        #expect(ring.held == 4)
        #expect(ring.overwritten == 6)
        #expect(ring.records.map(\.minute) == [6, 7, 8, 9])
        #expect(ring.records.map(\.events.processStart) == [6, 7, 8, 9])
    }

    @Test func `an earlier minute is counted in the newest row and noted`() {
        var ring = MinuteRing(capacity: 4)
        ring.withRow(at: 5) { $0.events.add(1, to: .fileOpen) }
        ring.withRow(at: 3) { $0.events.add(1, to: .fileOpen) }
        #expect(ring.records.map(\.minute) == [5])
        #expect(ring.records.first?.events.fileOpen == 2)
        #expect(ring.clockBackwards == 1)
    }

    @Test(arguments: [
        (UInt64(0), UInt64(0), UInt64(0)), (0, 59_999_999_999, 0), (0, 60_000_000_000, 1), (100, 50, 0),
        (5, 120_000_000_005, 2), (0, .max, UInt64.max / 60_000_000_000),
    ])
    func `minutes are counted from the start, and an earlier reading is minute zero`(
        start: UInt64,
        now: UInt64,
        minute: UInt64
    ) {
        #expect(MinuteClock.minute(start: start, now: now) == minute)
    }
}
