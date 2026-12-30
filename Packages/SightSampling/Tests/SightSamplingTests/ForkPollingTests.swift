// SPDX-License-Identifier: Apache-2.0

import SightSampling
import Testing

/// The schedule on which the fork watch reads a child it found: at once, then on a 10 ms grid up to 100 ms, then on a
/// 20 ms grid up to a second, then never again: the pass has it from there. The grid is the provider's, the same for
/// every child.
struct ForkPollingTests {
    @Test(arguments: [
        // (last read, next read), in milliseconds from the moment the child was found, on a slot of the grid.
        (0, 10), (1, 10), (10, 20), (50, 60), (90, 100), (99, 100),
        (100, 120), (101, 120), (119, 120), (120, 140), (555, 560), (980, 1000), (999, 1000),
    ])
    func `a child is read every 10 ms for its first 100 ms, then every 20 ms up to a second`(last: Int, next: Int) {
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
        #expect(ForkPolling.next(found: first, after: first) == .seconds(30) + .milliseconds(10))
        #expect(ForkPolling.next(found: second, after: second) == .seconds(30) + .milliseconds(10))
        // Past its first 100 ms a child moves to the 20 ms grid, whose slots are slots of the 10 ms grid too.
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(90)) ==
            .seconds(30) + .milliseconds(100))
        #expect(ForkPolling.next(found: second, after: .seconds(30) + .milliseconds(90)) ==
            .seconds(30) + .milliseconds(100))
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(100)) ==
            .seconds(30) + .milliseconds(120))
        #expect(ForkPolling.next(found: second, after: .seconds(30) + .milliseconds(100)) ==
            .seconds(30) + .milliseconds(120))
        // Its last read is the last slot within a second of its finding.
        #expect(ForkPolling.next(found: first, after: .seconds(30) + .milliseconds(980)) == .seconds(31))
        #expect(ForkPolling.next(found: first, after: .seconds(31)) == nil)
    }

    @Test func `a read that came late is not made up: the next is the first slot after it`() {
        let found = Duration.seconds(7)
        // A look held the fork watch for 37 ms: the slots it passed are not read.
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(41)) == found + .milliseconds(50))
        #expect(ForkPolling.next(found: found, after: found + .milliseconds(337)) == found + .milliseconds(340))
    }

    @Test func `a read before the child was found, as from a clock that went back, reads it at the first slot`() {
        let found = Duration.seconds(7)
        #expect(ForkPolling.next(found: found, after: found - .milliseconds(5)) == found + .milliseconds(10))
    }

    /// Moments all over the grid at which a child may be found.
    static let offsets = stride(from: 0, to: 20000, by: 1300).map { Duration.microseconds($0) }

    @Test(arguments: offsets)
    func `a child that lives a second has 56 reads, whose slots are never more than 20 ms apart`(offset: Duration) {
        let found = Duration.seconds(3) + offset
        var reads = [found]
        while let last = reads.last, let next = ForkPolling.next(found: found, after: last) {
            reads.append(next)
        }
        #expect(reads.count == 56)
        let apart = zip(reads, reads.dropFirst()).map { ($0, $1 - $0) }
        #expect(apart.map(\.1).max() == .milliseconds(20))
        #expect(apart.filter { $0.0 < found + .milliseconds(80) }.allSatisfy { $0.1 <= .milliseconds(10) })
        #expect(reads.last.map { $0 <= found + .seconds(1) && $0 > found + .milliseconds(980) } == true)
    }

    /// A read may come as long after its slot as the poll timer may fire late. What is held for longer than two such
    /// reads are apart is open at one of them, which is what the documents promise, and no more.
    @Test(arguments: offsets)
    func `reads as late as the timer allows are never more than 21 ms apart, and can be that`(offset: Duration) {
        let found = Duration.seconds(3) + offset
        var widest = Duration.zero
        for startsLate in [false, true] {
            var last = found
            var isLate = startsLate
            while let slot = ForkPolling.next(found: found, after: last) {
                let read = isLate ? slot + SamplingProvider.pollLeeway : slot
                widest = max(widest, read - last)
                last = read
                isLate.toggle()
            }
        }
        #expect(widest == .milliseconds(21))
    }
}
