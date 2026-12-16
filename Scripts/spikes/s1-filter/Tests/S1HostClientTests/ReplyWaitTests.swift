// SPDX-License-Identifier: Apache-2.0

@testable import S1HostClient
import Testing

/// The host's two waits that a reply ends (piece E2): the loopback buttons, and the second snapshot. Each wait ends by
/// its reply or when the host gives up on it, ends only its own request, and tells a late reply apart. The window's
/// glue (`HostModel`) is built only by the Xcode project; these hold the rule it follows.
struct ReplyWaitTests {
    @Test func `the second snapshot follows ten seconds after the first, and a wait is given up after fifteen`() {
        #expect(HostWaits.secondSnapshotSeconds == 10)
        #expect(HostWaits.replySeconds == 15)
    }

    @Test func `a reply ends its own wait once`() {
        var wait = ReplyWait()
        #expect(!wait.isWaiting)
        let number = wait.begin()
        #expect(wait.isWaiting)
        #expect(wait.waiting == number)
        let replied = wait.end(number)
        #expect(replied)
        #expect(!wait.isWaiting)
        // The host's giving up, after the reply came, finds nothing to end: the buttons are back already.
        let givenUp = wait.end(number)
        #expect(!givenUp)
    }

    @Test func `a wait given up on ends, and the reply that comes after is told apart as late`() {
        var wait = ReplyWait()
        let number = wait.begin()
        // No reply within the wait: the host gives up, and its controls work again.
        let givenUp = wait.end(number)
        #expect(givenUp)
        #expect(!wait.isWaiting)
        // The reply that comes later ends nothing: it is recorded as late.
        let late = wait.end(number)
        #expect(!late)
    }

    @Test func `a newer request takes the place of an older one, whose reply and giving up end nothing`() {
        var wait = ReplyWait()
        let older = wait.begin()
        let newer = wait.begin()
        #expect(older != newer)
        let olderEnded = wait.end(older)
        #expect(!olderEnded)
        #expect(wait.waiting == newer)
        let newerEnded = wait.end(newer)
        #expect(newerEnded)
        #expect(!wait.isWaiting)
    }

    @Test func `no number is given twice`() {
        var wait = ReplyWait()
        var numbers: Set<UInt64> = []
        for _ in 0 ..< 1000 {
            let number = wait.begin()
            #expect(numbers.insert(number).inserted)
            if number.isMultiple(of: 3) {
                _ = wait.end(number)
            }
        }
    }
}
