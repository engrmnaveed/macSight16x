// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct MetricRingTests {
    static let start = Date(timeIntervalSince1970: 1_796_342_400)

    static func point(_ seconds: Double, _ value: Double? = nil) -> MetricPoint {
        MetricPoint(time: start.addingTimeInterval(seconds), value: .known(value ?? seconds))
    }

    static func seconds(_ ring: MetricRing) -> [Double] {
        ring.map { $0.time.timeIntervalSince(start) }
    }

    @Test func `points come back oldest first`() {
        var ring = MetricRing()
        for second in 0 ..< 5 {
            ring.append(Self.point(Double(second)))
        }
        #expect(Self.seconds(ring) == [0, 1, 2, 3, 4])
        #expect(ring.latest == Self.point(4))
        #expect(ring.count == 5)
    }

    @Test func `an empty ring has no latest point and no window`() {
        let ring = MetricRing()
        #expect(ring.isEmpty)
        #expect(ring.latest == nil)
        #expect(ring.points(since: .distantPast).isEmpty)
        #expect(ring.points(last: 10).isEmpty)
    }

    // MARK: - Overflow

    @Test func `appending to a full ring drops its oldest point`() {
        var ring = MetricRing(capacity: 3)
        for second in 0 ..< 5 {
            ring.append(Self.point(Double(second)))
        }
        #expect(Self.seconds(ring) == [2, 3, 4])
        #expect(ring.count == 3)
    }

    @Test func `the standard ring keeps the hour and five minutes at one second`() {
        var ring = MetricRing()
        #expect(ring.capacity == 3900)
        for second in 0 ... 3900 {
            ring.append(Self.point(Double(second)))
        }
        #expect(ring.count == 3900)
        #expect(ring.first == Self.point(1))
        #expect(ring.latest == Self.point(3900))
    }

    @Test(arguments: [1, 2, 5, 10, 60])
    func `the five minutes cost only the extra reads at each pace`(pace: Int) {
        var old = MetricRing(capacity: 3600)
        var current = MetricRing()
        for second in stride(from: 0, through: 7800, by: pace) {
            let point = Self.point(Double(second))
            old.append(point)
            old.removePoints(through: point.time.addingTimeInterval(-3600))
            current.append(point)
            current.removePoints(through: point.time.addingTimeInterval(-MetricHistory.span))
        }
        let extra = current.count - old.count
        let bytes = extra * MemoryLayout<MetricPoint>.stride
        print("MEASURE \(pace)s, \(old.count) to \(current.count) points, \(bytes) extra bytes")
        print("MEASURE \(pace)s reserved bytes \(old.reservedBytes) to \(current.reservedBytes)")
        #expect(extra == 300 / pace)
    }

    @Test func `a ring read every five seconds keeps an hour in a fifth of the space`() {
        var ring = MetricRing()
        for step in 0 ..< 1440 {
            let time = Double(step * 5)
            ring.append(Self.point(time))
            ring.removePoints(through: Self.start.addingTimeInterval(time - 3600))
        }
        #expect(ring.count == 720)
        #expect(ring.first == Self.point(3600))
        #expect(ring.storedCount <= 1024)
    }

    @Test func `points at or before a date are dropped from the oldest end`() {
        var ring = MetricRing()
        for second in 0 ..< 10 {
            ring.append(Self.point(Double(second)))
        }
        ring.removePoints(through: Self.start.addingTimeInterval(6.5))
        #expect(Self.seconds(ring) == [7, 8, 9])
        ring.removePoints(through: Self.start.addingTimeInterval(100))
        #expect(ring.isEmpty)
        ring.append(Self.point(100))
        #expect(Self.seconds(ring) == [100])
    }

    /// Random appends and removals against a plain array that does the same thing slowly.
    @Test(arguments: 1 ... 10)
    func `wrapping and growing keep the points in order`(seed: UInt64) {
        var random = SeededRandom(seed: seed)
        var ring = MetricRing(capacity: 7)
        var model: [MetricPoint] = []
        var time = 0.0
        for _ in 0 ..< 500 {
            if random.next(upTo: 4) == 0 {
                let cutoff = Self.start.addingTimeInterval(time - Double(random.next(upTo: 6)))
                ring.removePoints(through: cutoff)
                while let first = model.first, first.time <= cutoff {
                    model.removeFirst()
                }
            } else {
                time += 1
                ring.append(Self.point(time))
                model.append(Self.point(time))
                if model.count > 7 {
                    model.removeFirst()
                }
            }
            #expect(Array(ring) == model)
        }
    }

    // MARK: - Windows

    @Test func `a window holds the points at or after its start`() {
        var ring = MetricRing()
        for second in 0 ..< 100 {
            ring.append(Self.point(Double(second)))
        }
        #expect(ring.points(since: Self.start.addingTimeInterval(97)).map(\.time) == [97, 98, 99].map {
            Self.start.addingTimeInterval($0)
        })
        #expect(ring.points(since: Self.start.addingTimeInterval(96.5)).count == 3)
        #expect(ring.points(since: Self.start.addingTimeInterval(1000)).isEmpty)
        #expect(ring.points(since: .distantPast).count == 100)
    }

    @Test func `the last few points come newest last`() {
        var ring = MetricRing(capacity: 4)
        for second in 0 ..< 6 {
            ring.append(Self.point(Double(second)))
        }
        #expect(ring.points(last: 2) == [Self.point(4), Self.point(5)])
        #expect(ring.points(last: 10).count == 4)
        #expect(ring.points(last: 0).isEmpty)
    }

    // MARK: - Time order

    @Test func `when the Mac's clock is set back, the points after the new one are dropped`() {
        var ring = MetricRing()
        for second in 0 ..< 10 {
            ring.append(Self.point(Double(second)))
        }
        ring.append(Self.point(6.5, 100))
        #expect(Self.seconds(ring) == [0, 1, 2, 3, 4, 5, 6, 6.5])
        ring.append(Self.point(6.5, 200))
        #expect(Self.seconds(ring) == [0, 1, 2, 3, 4, 5, 6, 6.5])
        #expect(ring.latest?.value == .known(200))
        ring.append(Self.point(-1))
        #expect(Self.seconds(ring) == [-1])
        #expect(ring.points(since: Self.start.addingTimeInterval(-1)).count == 1)
    }

    @Test func `a ring stays in time order whatever order points come in`() {
        var random = SeededRandom(seed: 7)
        var ring = MetricRing(capacity: 50)
        for _ in 0 ..< 1000 {
            ring.append(Self.point(Double(random.next(upTo: 400))))
            let times = Array(ring).map(\.time)
            #expect(times == times.sorted())
            #expect(Set(times).count == times.count)
        }
    }

    @Test func `a reading the source did not have stays unknown`() {
        var ring = MetricRing()
        ring.append(MetricPoint(time: Self.start, value: .unknown(.notReported)))
        #expect(ring.latest?.value == .unknown(.notReported))
        #expect(ring.latest?.value.isKnown == false)
    }
}
