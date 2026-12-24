// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The records behind an answer, read from the service that gives it (`SessionService.records(along:)`): the ones the
/// answer rests on, from memory, whatever else the service waits for.
@Suite("Session service: the records along a process's line", .hangCeiling)
struct SessionServiceRecordsTests {
    typealias Harness = SessionServiceTests.Harness

    /// A shell with an agent under it, which runs a tool, as the opening tells them.
    private struct Line {
        var harness: Harness
        let shell: ProcessKey
        let agent: ProcessKey
        let tool: ProcessKey

        init(bufferLimit: Int = ProviderStream.bufferLimit) async {
            harness = await Harness(bufferLimit: bufferLimit)
            shell = harness.world.start(501, .shell)
            agent = harness.world.start(700, .agent, parent: shell)
            tool = harness.world.start(701, .curl, parent: agent)
            await harness.send([.resynchronized])
        }

        /// The world's own records of these processes.
        func told(_ processes: ProcessKey...) -> [ObservedProcess] {
            processes.compactMap { harness.world.records[$0] }
        }
    }

    @Test func `the records an answer rests on come from where the answer does`() async {
        let line = await Line()
        let service = line.harness.service

        guard case let .answered(answer) = await service.attribution(of: line.tool) else {
            Issue.record("No answer for the tool.")
            return
        }
        let records = await service.records(along: line.tool)
        #expect(answer.attribution.session == engineRoot(line.agent))
        #expect(records == line.told(line.tool, line.agent, line.shell))
        #expect(records.count == 3)
        await service.stop()
    }

    @Test func `a process the service was never told of has none`() async {
        let line = await Line()
        let never = ProcessKey(pid: 900, startMicroseconds: EngineWorld.boot + 900)

        #expect(await line.harness.service.records(along: never).isEmpty)
        #expect(await line.harness.service.attribution(of: never) == .notYetSeen)
        await line.harness.service.stop()
    }

    /// The tool runs another program. Its record is the new one at once, and the answer is not given until it is worked
    /// out for that program: a caller that asks for the answer before and after never takes the one with the other.
    @Test func `the latest records stand before the answer is worked out for them`() async {
        var line = await Line()
        line.harness.world.tick()
        line.harness.world.exec(line.tool, .node)
        await line.harness.send()

        #expect(await line.harness.service.records(along: line.tool) == line.told(line.tool, line.agent, line.shell))
        #expect(await line.harness.service.attribution(of: line.tool) == .notYetResolved)

        await line.harness.goQuiet()
        guard case .answered = await line.harness.service.attribution(of: line.tool) else {
            Issue.record("No answer once the stream is quiet.")
            return
        }
        await line.harness.service.stop()
    }

    /// The provider does not come back from what the service asks of it, as one does that is busy with a look.
    @Test func `they are given while the provider holds the service up`() async {
        let line = await Line()
        let service = line.harness.service
        let provider = line.harness.provider
        provider.holdAttention(\.isWatched)
        let watching = Task { await service.setWatched(true) }
        await provider.waitForHeldAttention()

        let asked = Task { await service.records(along: line.tool) }
        #expect(await value(of: asked) == line.told(line.tool, line.agent, line.shell))

        provider.releaseAttention()
        #expect(await value(of: watching) != nil)
        await service.stop()
    }

    /// A reader that asks for nothing more, as the pipeline does while its store is slow.
    @Test func `they are given while a reader does not read`() async {
        var line = await Line(bufferLimit: 2)
        var stopped = SessionServiceTests.Reader(line.harness.service, number: 0)
        _ = await stopped.take(1)
        for pid: Int32 in 710 ... 715 {
            line.harness.world.tick()
            line.harness.world.start(pid, .curl, parent: line.agent)
            await line.harness.send()
            await line.harness.goQuiet()
        }
        #expect(await line.harness.service.state.buffer(of: 0)?.isBehind == true)

        for (pid, key) in line.harness.world.records.keys.map({ ($0.pid, $0) }) where (710 ... 715).contains(pid) {
            #expect(await line.harness.service.records(along: key) == line.told(key, line.agent, line.shell))
        }
        await line.harness.service.stop()
    }

    /// Observing stopped: what was held is still held, and is not said to be of now. That is the snapshot's to say.
    @Test func `they stand when the provider's stream has ended`() async {
        let line = await Line()
        await line.harness.goQuiet()
        line.harness.provider.finish()
        await line.harness.clock.waitForSleepers(1)

        #expect(await line.harness.service.snapshot().notObservedSince != nil)
        #expect(await line.harness.service.records(along: line.tool).count == 3)
        await line.harness.service.stop()
    }
}
