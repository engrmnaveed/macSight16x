// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One metric's points, oldest first, in a ring with a fixed upper size.
///
/// It keeps at most `capacity` points: appending to a full ring drops the oldest point. Its points are always in
/// time order: a point that is not later than the newest one replaces every point at or after its time, as happens
/// when the Mac's clock is set back. Its storage grows as it fills, up to `capacity`, so a metric read less often
/// takes less memory.
struct MetricRing: Sendable {
    /// The most points the ring keeps.
    let capacity: Int

    private var storage: ContiguousArray<MetricPoint> = []
    private var head = 0
    private(set) var count = 0

    /// Makes an empty ring that keeps at most `capacity` points, and at least one.
    init(capacity: Int = Int(MetricHistory.span)) {
        self.capacity = Swift.max(1, capacity)
    }

    /// The newest point, or `nil` when the ring is empty.
    var latest: MetricPoint? {
        last
    }

    /// How many points the ring has room for before it grows again. For tests of its size.
    var storedCount: Int {
        storage.count
    }

    /// Bytes reserved for the points, including spare slots, for size measurements.
    var reservedBytes: Int {
        storage.capacity * MemoryLayout<MetricPoint>.stride
    }

    /// Adds a point as the newest. Points at or after its time are dropped first, so the ring stays in time order, and
    /// a full ring drops its oldest point to make room.
    mutating func append(_ point: MetricPoint) {
        while let newest = last, newest.time >= point.time {
            count -= 1
        }
        if count < storage.count {
            storage[(head + count) % storage.count] = point
            count += 1
        } else if storage.count < capacity {
            if head != 0 {
                storage = ContiguousArray(self)
                head = 0
            }
            if storage.capacity == storage.count {
                storage.reserveCapacity(Swift.min(capacity, Swift.max(16, storage.count * 2)))
            }
            storage.append(point)
            count += 1
        } else {
            storage[head] = point
            head = (head + 1) % storage.count
        }
    }

    /// Drops points from the oldest end while they are at or before a date.
    mutating func removePoints(through date: Date) {
        while !isEmpty, storage[head].time <= date {
            head = (head + 1) % storage.count
            count -= 1
        }
        if isEmpty {
            head = 0
        }
    }

    /// The points at or after a date, oldest first. Costs only the points it returns.
    func points(since date: Date) -> [MetricPoint] {
        var start = count
        while start > 0, self[start - 1].time >= date {
            start -= 1
        }
        return Array(self[start ..< count])
    }

    /// The newest points, at most `limit` of them, oldest first.
    func points(last limit: Int) -> [MetricPoint] {
        Array(suffix(Swift.max(0, limit)))
    }
}

extension MetricRing: RandomAccessCollection {
    var startIndex: Int {
        0
    }

    var endIndex: Int {
        count
    }

    subscript(position: Int) -> MetricPoint {
        storage[(head + position) % storage.count]
    }
}
