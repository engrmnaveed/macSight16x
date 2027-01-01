// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Sources that are used only while watched, with nobody looking. `VitalsSamplerRestingTests` follows one run, from
/// launch to quit. Here are the other ways a call could come: a later run, a screen's question to the sampler, and any
/// code that calls a source by itself.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerUnwatchedTests {
    /// A second run in the same process has more to go by than the first: it may know the source, and what it can
    /// tell.
    @Test func `a later run leaves it alone too, whether or not it was used before`() async {
        let source = VitalsSamplerRestingTests.source()
        var run = await SamplerRun.start([source])
        await run.clock.waitForSleepers(until: [3600])
        await run.stop()

        run.start()
        await run.clock.waitForSleepers(until: [3600])
        await run.stop()
        #expect(await source.calls == 0)

        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        run.start()
        _ = await run.next(2)
        await run.stop()
        await run.sampler.setAttention(.background)
        let calls = await source.calls
        #expect(calls > 0)

        // The run waits for every call it made before it ends, so none can come after this.
        run.start()
        await run.clock.waitForSleepers(until: [3600])
        run.clock.advance(to: 3600)
        await run.clock.waitForSleepers(until: [7200])
        await run.stop()
        #expect(await source.calls == calls)
    }

    @Test func `a screen that asks the sampler for anything it has does not reach the source`() async {
        let source = VitalsSamplerRestingTests.source()
        let run = await SamplerRun.start([source])
        await run.clock.waitForSleepers(until: [3600])
        let provider: any VitalsProvider = run.sampler
        let metric = StandIn.metric
        #expect(await provider.capabilities().isEmpty)
        #expect(await provider.capabilities(of: "sensors") == nil)
        #expect(await provider.latestSample(of: "sensors") == nil)
        #expect(await provider.metrics(of: "sensors").isEmpty)
        #expect(await provider.latest(of: metric) == nil)
        #expect(await provider.points(of: metric, since: .distantPast).isEmpty)
        #expect(await provider.points(of: metric, last: 10).isEmpty)
        #expect(await provider.gaps(of: "sensors", since: .distantPast).isEmpty)
        #expect(await provider.facts(CPUFacts.self) == .unknown(.notCovered))
        _ = await provider.updates()
        // Time for a call made on the side. The next test makes certain that there is none.
        for _ in 0 ..< 1000 {
            await Task.yield()
        }
        await run.stop()
        #expect(await source.calls == 0)
    }

    /// The other tests see a call only if it comes while they look, and one made in a task of its own can come later.
    /// So the code is read as well: a source is called from these lines and no other, each of them a step of the run
    /// that the other tests hold to the rules. A new line fails this, wherever in the package it is.
    @Test func `the run makes every call on a source, from eight lines, and no other code makes one`() throws {
        let calls = try DeviceRegistryTests.lines { line in
            let call = /(\b(?:capabilities\(\)|readFacts\(\)|letGo\(\)|sample\(context:)|\bsource\.connect\()/
            return !line.contains("func ")
                && (line.contains("source.discardAnswer(") || !DeviceRegistryTests.names(call, in: line).isEmpty)
        }
        #expect(calls == [
            "VitalsSampler.swift": [
                "result = try await .success(source.sample(context: context))", "await source.discardAnswer()",
            ],
            "VitalsSampler+Asking.swift": [
                "await source.connect(requests)", "let capabilities = await source.capabilities()",
                "await source.discardAnswer()",
            ],
            "VitalsSampler+Facts.swift": ["return try await .success(source.readFacts())"],
            "VitalsSampler+Resting.swift": ["await source.letGo()", "await sources[id]?.letGo()"],
            // Two that call no source: a question to the sampler, and the temperature source's own list of sensors.
            "VitalsProvider.swift": ["await capabilities()[source]"],
            "TemperatureSource.swift": ["sensors.letGo()"],
        ])
    }
}
