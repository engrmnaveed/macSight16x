// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import Testing

/// When a store that could not clear where the browsers connected is asked again (store.md §15.9).
struct FlowCoreScrubTests {
    private static let another = BrowserList(
        bundlePaths: [ObservedString("/Applications/Another.app")],
        signatures: []
    )

    /// The times at which the store is asked to clear, over some hours in which it never can.
    private static func attempts(_ bench: inout CoreBench, hours: Int) -> [Double] {
        var times: [Double] = []
        for minute in 0 ..< hours * 60 {
            let before = bench.sink.steps.count { $0 == "scrub" }
            bench.sink.failures = [.writeFailed]
            bench.pass(60)
            let count = bench.sink.steps.count { $0 == "scrub" } - before
            #expect(count <= 1, "minute \(minute)")
            if count > 0 {
                times.append(Double(minute + 1))
            }
        }
        return times
    }

    /// As on a disk that stays full.
    @Test func `each failure doubles the wait, up to an hour, and a success ends it`() {
        var bench = CoreBench()
        bench.sink.failures = [.writeFailed]
        bench.tick()
        #expect(bench.sink.steps == ["scrub"])
        #expect(Self.attempts(&bench, hours: 5) == [1, 3, 7, 15, 31, 63, 123, 183, 243])
        #expect(!bench.sink.steps.contains("readLeftovers"), "nothing else is asked of the store meanwhile")
        bench.sink.failures = []
        bench.pass(3600)
        #expect(bench.sink.steps.contains("readLeftovers"))
        // The next list that cannot be cleared by is tried again as soon as the first.
        bench.sink.failures = [.writeFailed]
        bench.core.use(Self.another)
        bench.tick()
        #expect(Self.attempts(&bench, hours: 1).prefix(3) == [1, 3, 7])
    }

    /// From then on the store gives no far end of theirs, so it must not learn of them an hour late.
    @Test func `a new list is told to the store at once, however long an older one was to wait`() {
        var bench = CoreBench()
        bench.sink.failures = [.writeFailed]
        bench.tick()
        _ = Self.attempts(&bench, hours: 2)
        let asked = bench.sink.steps.count
        bench.core.use(Self.another)
        bench.sink.failures = []
        bench.tick()
        #expect(bench.sink.steps.dropFirst(asked).first == "scrub")
        #expect(bench.sink.browsers == bench.core.browsers)
    }

    @Test func `a new list that cannot be cleared by either is tried again as soon as a first one`() {
        var bench = CoreBench()
        bench.sink.failures = [.writeFailed]
        bench.tick()
        _ = Self.attempts(&bench, hours: 2)
        bench.core.use(Self.another)
        bench.sink.failures = [.writeFailed]
        bench.tick()
        #expect(Self.attempts(&bench, hours: 1).prefix(3) == [1, 3, 7])
    }

    /// It has less to clear than before, or nothing.
    @Test func `after an erase the store is asked at once, and again as soon as the first time`() {
        var bench = CoreBench()
        bench.sink.failures = [.writeFailed]
        bench.tick()
        _ = Self.attempts(&bench, hours: 2)
        let asked = bench.sink.steps.count
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.sink.failures = [.writeFailed]
        bench.tick()
        #expect(bench.sink.steps.dropFirst(asked) == ["scrub"])
        #expect(Self.attempts(&bench, hours: 1).prefix(3) == [1, 3, 7])
    }

    /// The failures before it cleared say nothing of the next.
    @Test func `a store that has cleared and then no longer knows the list is told as soon as the first time`() {
        var bench = CoreBench()
        bench.sink.failures = [.writeFailed]
        bench.tick()
        #expect(Self.attempts(&bench, hours: 2).last == 63)
        let asked = bench.sink.steps.count
        // Asked at 123 minutes, 15 seconds after that, and a minute after that.
        bench.sink.failures = [nil, .browsersNotNamed, .writeFailed]
        bench.pass(300)
        let since = bench.sink.steps.dropFirst(asked)
        #expect(since.prefix(5) == ["scrub", "readLeftovers", "scrub", "scrub", "readLeftovers"])
    }

    @Test func `one named while an older one is being cleared by does not wait when that fails`() {
        var bench = CoreBench()
        bench.storeAnswers = false
        bench.tick()
        bench.core.use(Self.another)
        bench.sink.failures = [.writeFailed]
        bench.answerStore()
        bench.tick()
        #expect(bench.sink.steps.prefix(2) == ["scrub", "scrub"])
        #expect(bench.sink.browsers == bench.core.browsers)
    }
}
