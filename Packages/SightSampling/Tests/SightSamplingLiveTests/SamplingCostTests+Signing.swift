// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightSampling
import SightSamplingLive
import Testing

extension SamplingCostTests {
    /// The same warm check through the queue each time. Only this process is read.
    @Test(.enabled(if: SamplingCostTests.measure == "signing-limit"))
    func `one healthy signature through the queue`() async throws {
        let facts = try #require(LiveSigningReaderTests.facts(getpid()))
        guard case let .known(path) = facts.executablePath else {
            Issue.record("The test process has no path")
            return
        }
        let request = SigningRequest(key: facts.key, path: path, priority: .rest)
        let queue = SigningQueue(reader: LiveSigningReader())
        let budget = SigningBudget.proposed(for: .seconds(1))
        func check() async {
            queue.forget([facts.key])
            queue.plan([request], budget: budget)
            await queue.idle()
        }
        await check()
        let count = 1000
        let before = Usage.now()
        let elapsed = await SuspendingClock().measure {
            for _ in 0 ..< count {
                await check()
            }
        }
        let cpu = (Usage.now().cpu - before.cpu) / Double(count)
        #expect(queue.counts.signed == count + 1)
        print(String(
            format: "Per check, %d checks, %.1f µs CPU, %.1f µs elapsed",
            count, cpu * 1e6, elapsed.seconds * 1e6 / Double(count)
        ))
    }
}
