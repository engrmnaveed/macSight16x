// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
@testable import SightVitals
import Testing

/// What a change of memory pressure does: through the handler's own function, which the test calls as the dispatch
/// source would. Nothing here raises the Mac's memory pressure.
@Suite(.timeLimit(.minutes(10)))
struct MemoryPressureWatcherTests {
    @Test func `a change of pressure stores the level and asks for a read, and nothing more`() {
        let level = MemoryPressureLevel()
        let requests = WatcherRequests()
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "memory", on: line))
        MemoryPressureWatcher.handle(.warning, level: level, requests: requests)
        #expect(level.current == .known(.warning))
        #expect(line.take() == .init(readSoon: ["memory"]))
    }

    @Test func `before a run, and after one, a change of pressure asks nothing`() {
        let level = MemoryPressureLevel()
        let requests = WatcherRequests()
        MemoryPressureWatcher.handle(.critical, level: level, requests: requests)
        #expect(level.current == .known(.critical))
        let line = SourceRequestLine()
        requests.connect(SourceRequests(of: "memory", on: line))
        line.close()
        MemoryPressureWatcher.handle(.normal, level: level, requests: requests)
        #expect(line.take().isEmpty)
    }

    @Test func `a storm of changes is read once a second, and wakes the sampler at most once a second`() async {
        let level = MemoryPressureLevel()
        let requests = WatcherRequests()
        let memory = MemorySource(
            read: { MemoryFixtures.typical },
            physicalMemory: { MemoryFixtures.physicalMemory },
            pressure: { level.current },
            pressureRequests: requests
        )
        let clock = ManualClock()
        // Nobody watches it: its own reads are five seconds apart.
        var run = await SamplerRun.start([memory], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [5])
        let before = await StormCounts.now(run)
        for second in 1 ... 10 {
            await withTaskGroup(of: Void.self) { group in
                for thread in 0 ..< 4 {
                    group.addTask {
                        for call in 0 ..< 2500 {
                            let event: DispatchSource.MemoryPressureEvent = (call + thread).isMultiple(of: 2)
                                ? .warning : .normal
                            MemoryPressureWatcher.handle(event, level: level, requests: requests)
                        }
                    }
                }
            }
            await clock.waitForSleepers(until: [Double(second)])
            clock.advance(to: Double(second))
            guard case let .sampled(sample)? = await run.next(1).first else {
                Issue.record("No read at \(second) s")
                break
            }
            #expect(sample.time == clock.date(Double(second)))
        }
        let counts = await StormCounts.now(run).since(before)
        #expect(counts.takes == StormCounts.takes(seconds: 10))
        #expect(counts.arrivals <= StormCounts.arrivalBound)
        #expect(counts.passes <= counts.passBound(seconds: 10))
        await run.stop()
    }

    @Test func `memory sources made and dropped many times leave no pressure source behind`() async throws {
        var pressureSources: [any DispatchSourceMemoryPressure] = []
        for _ in 0 ..< 100 {
            let memory = MemorySource()
            await memory.connect(SourceRequests(of: "memory", on: SourceRequestLine()))
            try pressureSources.append(#require(memory.pressureWatcher?.pressureSource))
        }
        // Each watcher cancels its dispatch source when it goes, with its source. Nothing says so, so this looks, for
        // as long as the test's time limit allows.
        while !Task.isCancelled, pressureSources.contains(where: { !$0.isCancelled }) {
            await Task.yield()
        }
        let allCancelled = pressureSources.allSatisfy(\.isCancelled)
        #expect(allCancelled)
    }
}
