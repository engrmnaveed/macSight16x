// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import Testing

/// A row of the meter's list on its way to another place (E2; docs/engineering/views.md §17.7): where it would land,
/// and where every row stands meanwhile.
struct MeterRowDragTests {
    private static let height = SettingsLayout.meterRowHeight

    private static func offsets(_ drag: MeterRowDrag) -> [CGFloat] {
        (0 ..< drag.count).map { drag.offset(at: $0) }
    }

    @Test func `a row takes the place it covers most of`() {
        for (distance, place) in [(0, 0), (17, 0), (19, 1), (53, 1), (55, 2), (72, 2)] as [(CGFloat, Int)] {
            #expect(MeterRowDrag(from: 0, count: 3, distance: distance).place == place, "\(distance)")
            #expect(MeterRowDrag(from: 2, count: 3, distance: -distance).place == 2 - place, "\(-distance)")
        }
    }

    @Test func `the rows between its old place and its new one make room`() {
        #expect(Self.offsets(MeterRowDrag(from: 0, count: 4, distance: 80)) == [80, -Self.height, -Self.height, 0])
        #expect(Self.offsets(MeterRowDrag(from: 3, count: 4, distance: -40)) == [0, 0, Self.height, -40])
        #expect(Self.offsets(MeterRowDrag(from: 1, count: 4, distance: 10)) == [0, 10, 0, 0])
    }

    @Test func `a row never leaves the list`() {
        let down = MeterRowDrag(from: 1, count: 3, distance: 900)
        #expect(down.place == 2)
        #expect(Self.offsets(down) == [0, Self.height, -Self.height])
        let above = MeterRowDrag(from: 1, count: 3, distance: -900)
        #expect(above.place == 0)
        #expect(Self.offsets(above) == [Self.height, -Self.height, 0])
        let alone = MeterRowDrag(from: 0, count: 1, distance: 50)
        #expect(alone.place == 0)
        #expect(Self.offsets(alone) == [0])
    }

    /// At every distance the rows stand in places of their own: no two but the dragged one's share one.
    @Test func `the others always fill the places the dragged one leaves`() {
        for count in 1 ... 4 {
            for from in 0 ..< count {
                for distance in stride(from: CGFloat(-160), through: 160, by: 4) {
                    let drag = MeterRowDrag(from: from, count: count, distance: distance)
                    let places = (0 ..< count).filter { $0 != from }.map {
                        $0 + Int(drag.offset(at: $0) / Self.height)
                    }
                    #expect(Set(places + [drag.place]) == Set(0 ..< count), "\(from) of \(count) at \(distance)")
                }
            }
        }
    }
}
