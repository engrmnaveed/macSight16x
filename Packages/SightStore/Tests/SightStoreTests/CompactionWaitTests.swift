// SPDX-License-Identifier: Apache-2.0

import SightFlows
@testable import SightStore
import Testing

/// How long an owed compaction waits after one that could not run (store.md §15.8).
struct CompactionWaitTests {
    @Test func `the first waits ten minutes, whatever it is owed for`() {
        #expect(CompactionWait().next(for: .cleared) == .seconds(600))
        #expect(CompactionWait().next(for: .aged) == .seconds(600))
        #expect(CompactionWait().failure == nil)
    }

    @Test func `for what was cleared the wait doubles up to an hour`() {
        var wait = CompactionWait()
        var waits: [Duration] = []
        for _ in 0 ..< 6 {
            wait.failed(.noRoom, owedFor: .cleared)
            waits.append(wait.next(for: .cleared))
        }
        #expect(waits == [600, 1200, 2400, 3600, 3600, 3600].map { .seconds($0) })
        #expect(wait.failure == .noRoom)
    }

    @Test func `for age alone it is a day each time`() {
        var wait = CompactionWait()
        for _ in 0 ..< 3 {
            wait.failed(.busy, owedFor: .aged)
            #expect(wait.next(for: .aged) == .seconds(86400))
        }
    }

    @Test func `what was cleared does not wait as long as what failed before it for age`() {
        var wait = CompactionWait()
        for _ in 0 ..< 5 {
            wait.failed(.noRoom, owedFor: .aged)
        }
        #expect(wait.next(for: .cleared) == .seconds(600))
        wait.failed(.noRoom, owedFor: .cleared)
        #expect(wait.next(for: .cleared) == .seconds(600), "its first failure")
    }
}
