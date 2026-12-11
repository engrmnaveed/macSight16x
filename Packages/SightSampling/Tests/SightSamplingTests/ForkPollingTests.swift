// SPDX-License-Identifier: Apache-2.0

import SightSampling
import Testing

/// The schedule on which the fork watch reads a child it found: at once, then every 2 ms up to 100 ms, then every
/// 10 ms up to a second, then never again: the pass has it from there.
struct ForkPollingTests {
    @Test(arguments: [
        // (last read, next read), in milliseconds from the moment the child was found.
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

    @Test func `the schedule reads a child that lives a second 140 times`() {
        let found = Duration.zero
        var reads = 1
        var last = found
        while let next = ForkPolling.next(found: found, after: last) {
            reads += 1
            last = next
        }
        #expect(reads == 1 + 50 + 90)
        #expect(last == .seconds(1))
    }
}
