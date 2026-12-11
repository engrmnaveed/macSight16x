// SPDX-License-Identifier: Apache-2.0

import SightSampling
import Testing

/// The schedule on which the fork watch reads a child it found: at once, then on a 2 ms grid up to 100 ms, then on a
/// 10 ms grid up to a second, then never again: the pass has it from there. The grid is the provider's, the same for
/// every child.
struct ForkPollingTests {
    @Test(arguments: [
        // (last read, next read), in milliseconds from the moment the child was found, on a slot of the grid.
        (0, 2), (1, 2), (2, 4), (50, 52), (98, 100), (99, 100),
        (100, 110), (101, 110), (109, 110), (110, 120), (555, 560), (990, 1000), (999, 1000),
    ])
    func `a child is read every 2 ms for its first 100 ms, then every 10 ms up to a second`(last: Int, next: Int) {
        let found = Duration.seconds(30)
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(last)) == found + .milliseconds(next))
    }

    @Test(arguments: [1000, 1001, 1500, 60000])
    func `after a second the child is left to the pass`(last: Int) {
        let found = Duration.seconds(30)
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(last)) == nil)
    }

    @Test func `the slots are the provider's grid, so children found apart are read in the same rounds`() {
        let first = Duration.seconds(30) + .microseconds(700)
        let second = Duration.seconds(30) + .microseconds(1300)
        #expect(ForkPolling.next(found: first, after: first) == .seconds(30) + .milliseconds(2))
        #expect(ForkPolling.next(found: second, after: second) == .seconds(30) + .milliseconds(2))
        // Past its first 100 ms a child moves to the 10 ms grid, whose slots are slots of the 2 ms grid too.
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(98)) ==
            .seconds(30) + .milliseconds(100))
        #expect(ForkPolling.next(found: second, after: .seconds(30) + .milliseconds(98)) ==
            .seconds(30) + .milliseconds(100))
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(100)) ==
            .seconds(30) + .milliseconds(110))
        #expect(ForkPolling.next(found: second, after: .seconds(30) + .milliseconds(100)) ==
            .seconds(30) + .milliseconds(110))
        // Its last read is the last slot within a second of its finding.
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(990)) == .seconds(31))
        #expect(ForkPolling.next(found: first, after: .seconds(31)) == nil)
    }

    @Test func `a read that came late is not made up: the next is the first slot after it`() {
        let found = Duration.seconds(7)
        // A look held the fork watch for 37 ms: the slots it passed are not read.
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(41)) == found + .milliseconds(42))
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(337)) == found + .milliseconds(340))
    }

    @Test func `a read before the child was found, as from a clock that went back, reads it at the first slot`() {
        let found = Duration.seconds(7)
        #expect(ForkPolling.next(found: found, after: found - .milliseconds(5)) == found + .milliseconds(2))
    }

    @Test(arguments: [Duration.zero, .microseconds(700), .milliseconds(5) + .microseconds(1)])
    func `the schedule reads a child that lives a second about 140 times`(offset: Duration) {
        let found = Duration.seconds(3) + offset
        var reads = 1
        var last = found
        while let next = ForkPolling.next(found: found, after: last) {
            reads += 1
            last = next
        }
        #expect((140 ... 141).contains(reads), "\(reads) reads")
        #expect(last <= found + .seconds(1) && last > found + .milliseconds(990))
    }
}
