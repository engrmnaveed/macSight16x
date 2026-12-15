// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// Lost events from sequence numbers: jumps forward are losses, a marked new start is never one, and the numbers wrap.
struct SequenceGapTests {
    private static func counter(_ numbers: [UInt64]) -> SequenceGapCounter {
        var counter = SequenceGapCounter()
        for number in numbers {
            counter.observe(number)
        }
        return counter
    }

    /// Reads each number in turn and gives back the events lost before each.
    private static func losses(_ counter: inout SequenceGapCounter, _ numbers: [UInt64]) -> [UInt64] {
        numbers.map { counter.observe($0) }
    }

    @Test func `numbers one apart lose nothing, from any first number`() {
        #expect(Self.counter([7, 8, 9, 10]).lost == 0)
        #expect(Self.counter([UInt64.max - 5]).lost == 0)
    }

    @Test func `a jump forward is that many events lost`() {
        var counter = SequenceGapCounter()
        let losses = Self.losses(&counter, [1, 2, 6, 7])
        #expect(losses == [0, 0, 3, 0])
        #expect(counter.lost == 3)
        #expect(counter.notAscending == 0)
    }

    @Test func `the numbers wrap: the number after the largest is zero`() {
        #expect(Self.counter([.max - 1, .max, 0, 1]).lost == 0)
        let gapAcross = Self.counter([.max - 1, 1])
        #expect(gapAcross.lost == 2)
        #expect(gapAcross.notAscending == 0)
    }

    @Test func `a marked new start is a new baseline, never a loss`() {
        var counter = Self.counter([100, 101, 102])
        counter.markNewStart()
        let afterFirst = Self.losses(&counter, [1, 2])
        #expect(afterFirst == [0, 0])
        counter.markNewStart()
        let afterSecond = Self.losses(&counter, [5000])
        #expect(afterSecond == [0])
        #expect(counter.lost == 0)
        #expect(counter.notAscending == 0)
        #expect(counter.starts == 2)
    }

    @Test func `a step back with no start marked is counted apart, and read as no loss`() {
        var counter = Self.counter([100, 101])
        let losses = Self.losses(&counter, [3, 4, 4])
        #expect(losses == [0, 0, 0])
        #expect(counter.lost == 0)
        #expect(counter.notAscending == 2)
    }

    @Test func `the largest forward jump is a loss, and one more is a step back`() {
        #expect(Self.counter([0, SequenceGapCounter.largestGap + 1]).lost == SequenceGapCounter.largestGap)
        let back = Self.counter([0, SequenceGapCounter.largestGap + 2])
        #expect(back.lost == 0)
        #expect(back.notAscending == 1)
    }
}
