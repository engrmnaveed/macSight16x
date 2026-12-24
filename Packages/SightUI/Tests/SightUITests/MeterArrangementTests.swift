// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// Which rows the meter shows and in what order (E2, BAR-4): every row has one place, and one row at least is on.
struct MeterArrangementTests {
    /// Every order of the four rows.
    static let orders: [[MeterRow]] = permutations(of: MeterRow.allCases)

    /// Every set of rows a person can turn off: all but the whole.
    static let hiddenSets: [Set<MeterRow>] = (0 ..< (1 << MeterRow.allCases.count) - 1).map { bits in
        Set(MeterRow.allCases.enumerated().filter { bits & (1 << $0.offset) != 0 }.map(\.element))
    }

    static func permutations(of rows: [MeterRow]) -> [[MeterRow]] {
        guard rows.count > 1 else { return [rows] }
        return rows.flatMap { first in
            permutations(of: rows.filter { $0 != first }).map { [first] + $0 }
        }
    }

    /// An arrangement keeps its promises: every row once, one at least on, and the rows shown in their order.
    static func check(_ arrangement: MeterArrangement, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(arrangement.order.count == MeterRow.allCases.count, sourceLocation: sourceLocation)
        #expect(Set(arrangement.order) == Set(MeterRow.allCases), sourceLocation: sourceLocation)
        #expect(!arrangement.shown.isEmpty, sourceLocation: sourceLocation)
        #expect(
            arrangement.shown == arrangement.order.filter { !arrangement.hidden.contains($0) },
            sourceLocation: sourceLocation
        )
    }

    @Test func `the standard meter shows CPU, memory, network and agents, in that order`() {
        #expect(MeterArrangement.standard.order == [.cpu, .memory, .network, .agents])
        #expect(MeterArrangement.standard.shown == [.cpu, .memory, .network, .agents])
        #expect(MeterArrangement.standard.hidden.isEmpty)
        #expect(MeterArrangement() == .standard)
    }

    @Test func `every order with every set of rows off is kept as given`() {
        #expect(Self.orders.count == 24)
        #expect(Self.hiddenSets.count == 15)
        for order in Self.orders {
            for hidden in Self.hiddenSets {
                let arrangement = MeterArrangement(order: order, hidden: hidden)
                Self.check(arrangement)
                #expect(arrangement.order == order)
                #expect(arrangement.hidden == hidden)
            }
        }
    }

    /// What was kept by hand, or by a version with other rows, can lack a row or name one twice.
    @Test func `a row that is missing goes last, in the standard order, and one named twice keeps its first place`() {
        #expect(MeterArrangement(order: [.network]).order == [.network, .cpu, .memory, .agents])
        #expect(MeterArrangement(order: [.agents, .cpu, .agents, .cpu]).order == [.agents, .cpu, .memory, .network])
        #expect(MeterArrangement(order: []).order == MeterArrangement.standard.order)
    }

    @Test func `with every row off, every row is on`() {
        let arrangement = MeterArrangement(order: [.agents], hidden: Set(MeterRow.allCases))
        #expect(arrangement.hidden.isEmpty)
        #expect(arrangement.shown == [.agents, .cpu, .memory, .network])
    }

    @Test func `a row turned off leaves the meter, and comes back to its place`() {
        var arrangement = MeterArrangement(order: [.network, .cpu, .agents, .memory])
        arrangement.setShown(false, for: .cpu)
        #expect(arrangement.shown == [.network, .agents, .memory])
        #expect(!arrangement.isShown(.cpu))
        arrangement.setShown(true, for: .cpu)
        #expect(arrangement == MeterArrangement(order: [.network, .cpu, .agents, .memory]))
    }

    /// The agents' row is like the others: nothing in the first release holds a connection, so nothing needs it on.
    @Test func `the last row that is on cannot be turned off, whichever it is`() {
        for last in MeterRow.allCases {
            var arrangement = MeterArrangement.standard
            for row in MeterRow.allCases where row != last {
                #expect(arrangement.canChange(row))
                arrangement.setShown(false, for: row)
            }
            #expect(arrangement.shown == [last])
            #expect(!arrangement.canChange(last))
            #expect(MeterRow.allCases.filter { $0 != last }.allSatisfy { arrangement.canChange($0) })
            arrangement.setShown(false, for: last)
            #expect(arrangement.shown == [last])
        }
    }

    @Test func `a row moves to a place, and the others close up`() {
        var arrangement = MeterArrangement.standard
        arrangement.move(.agents, to: 0)
        #expect(arrangement.order == [.agents, .cpu, .memory, .network])
        arrangement.move(.agents, to: 2)
        #expect(arrangement.order == [.cpu, .memory, .agents, .network])
        arrangement.move(.cpu, to: 3)
        #expect(arrangement.order == [.memory, .agents, .network, .cpu])
    }

    @Test func `a place past either end is the end`() {
        var arrangement = MeterArrangement.standard
        arrangement.move(.memory, to: 40)
        #expect(arrangement.order == [.cpu, .network, .agents, .memory])
        arrangement.move(.memory, to: -3)
        #expect(arrangement.order == [.memory, .cpu, .network, .agents])
    }

    /// "Move up" and "Move down", for the keyboard and VoiceOver.
    @Test func `a row moves one place up or down, and not past an end`() {
        var arrangement = MeterArrangement.standard
        #expect(!arrangement.canMove(.cpu, .higher))
        #expect(arrangement.canMove(.cpu, .lower))
        #expect(arrangement.canMove(.agents, .higher))
        #expect(!arrangement.canMove(.agents, .lower))
        arrangement.move(.cpu, .lower)
        #expect(arrangement.order == [.memory, .cpu, .network, .agents])
        arrangement.move(.agents, .higher)
        #expect(arrangement.order == [.memory, .cpu, .agents, .network])
        arrangement.move(.memory, .higher)
        arrangement.move(.network, .lower)
        #expect(arrangement.order == [.memory, .cpu, .agents, .network])
    }

    /// A row that is off keeps its place, and moves like the others.
    @Test func `every change keeps every row, and one on`() {
        for order in Self.orders {
            for hidden in Self.hiddenSets {
                let start = MeterArrangement(order: order, hidden: hidden)
                for row in MeterRow.allCases {
                    for place in -1 ... 4 {
                        var moved = start
                        moved.move(row, to: place)
                        Self.check(moved)
                        #expect(moved.hidden == start.hidden)
                        #expect(moved.order.filter { $0 != row } == start.order.filter { $0 != row })
                    }
                    for isShown in [true, false] {
                        var changed = start
                        changed.setShown(isShown, for: row)
                        Self.check(changed)
                        #expect(changed.order == start.order)
                    }
                }
            }
        }
    }
}
