// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A provider that can never read a signature, in one run of Sight, and one that can in another. No provider says so
/// today. What the session's row knows of its program then changes though the list of browsers does not (store.md
/// §15.8 and §15.9).
struct SessionUncoveredSignatureTests {
    /// The registry knows the agent by where its program is. Sight's own list knows it by signature under another
    /// file name. Both are invented.
    private static let agent = ToldLife.Agent(
        path: "/opt/example/bin/example-cli",
        signature: ProgramSignature(storedTeam: "EXAMPLETM2", storedIdentifier: "com.example.web-agent")!
    )
    private static let listed = BrowserList(bundlePaths: [], signatures: [
        BrowserSignature(
            teamIdentifier: "EXAMPLETM2", signingIdentifier: "com.example.web-agent", programName: "web-agent"
        ),
    ])

    private static func registry() throws -> AgentMatcher {
        let bytes = Array("""
        {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[{"key":"example-cli",\
        "name":"Example CLI","vendor":"Example Vendor","kind":"agent","surface":"cli","sessionRoot":true,\
        "match":[{"kind":"executablePath","directory":"/opt/example/bin","name":"example-cli"}],\
        "modelHosts":[],"defaultScope":"coding-agent"}]}
        """.utf8)
        return try AgentMatcher(AgentRegistry(decoding: bytes), digest: #require(RegistryDigest.sha256(of: bytes)))
    }

    /// One life of Sight over the database that the lives share, with one list from the first to the last.
    private static func life(
        over flows: FlowsDatabase,
        _ list: BrowserList,
        readsSignatures: Bool,
        at now: Double = 0
    ) async throws -> StoreBench {
        var agent = agent
        agent.isSignatureCovered = readsSignatures
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(
            store, [], sources: [.sampling, .contentFilter(watchOnly: true)], browsers: list, at: now
        )
        bench.seam = try ToldLife.seam(of: [agent], ToldRecognizer(registry(), answers: [:]), now)
        await bench.subscribe()
        return bench
    }

    @Test(arguments: [true, false])
    func `a file named like a listed browser costs the session its far ends until its signature is read`(
        isDefault: Bool
    ) async throws {
        let app = ObservedString("/Applications/Example.app")
        let browser = BrowserSignature(
            teamIdentifier: "EXAMPLETM2", signingIdentifier: "com.example.web", programName: "example-cli"
        )
        let list = BrowserList(
            defaultBrowser: isDefault ? app : nil, bundlePaths: isDefault ? [] : [app], signatures: [],
            personsSignatures: isDefault ? .init(ofDefault: [browser]) : .init(ofAdded: [browser])
        )
        let flows = try await FlowsDatabase.make(withGraph: false)
        var before = try await Self.life(over: flows, list, readsSignatures: false)
        let old = PipelineFlow(1, of: ToldLife.tool, host: PipelineFlow.browsersHost)
        await before.appear(old)
        await before.pass(5)
        await before.commit()
        #expect(try await before.records().isEmpty)
        await before.pass(15)
        #expect(before.core.counts.farEndsNotKept.timeLimit == 1)
        let record = try await before.record(old)
        #expect(record.attribution.rootProgram?.signing == .unknown(.notCovered))
        #expect(record.facts.isFarEndNotKept)
        _ = await before.quit()
        #expect(try flows.copiesOfBrowsersHost() == 0)

        var after = try await Self.life(over: flows, list, readsSignatures: true, at: 60)
        let new = PipelineFlow(2, of: ToldLife.tool, at: 60, host: PipelineFlow.browsersHost)
        await after.appear(new)
        await after.pass(20)
        let next = try await after.record(new)
        #expect(next.attribution.session == record.attribution.session)
        #expect(next.attribution.rootProgram?.signing.isKnown == true)
        #expect(next.facts.remote == .known(new.remote))
        #expect(try await after.record(old).facts.isFarEndNotKept)
        _ = await after.quit()
    }

    /// The program is a browser's from the moment its signature is read, and what an earlier run stored is found by
    /// the day's search. An honest agent's session loses nothing by it.
    @Test(arguments: [true, false])
    func `what was stored before a signature could be read is cleared by the day's search`(
        isListed: Bool
    ) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let list = isListed ? Self.listed : Made.unrelated
        var before = try await Self.life(over: flows, list, readsSignatures: false)
        let old = PipelineFlow(1, of: ToldLife.tool, host: PipelineFlow.browsersHost)
        await before.appear(old)
        await before.pass(20)
        #expect(try await before.record(old).facts.remote == .known(old.remote), "or the test shows nothing")
        #expect(try await before.record(old).attribution.rootProgram?.signing == .unknown(.notCovered))
        _ = await before.quit()

        var after = try await Self.life(over: flows, list, readsSignatures: true, at: 60)
        let new = PipelineFlow(2, of: ToldLife.tool, at: 60, host: PipelineFlow.browsersHost)
        await after.appear(new)
        await after.pass(20)
        #expect(try await after.record(new).facts.isFarEndNotKept == isListed)
        #expect(try await after.record(new).attribution.rootProgram?.signing.isKnown == true, "the row learned it")
        #expect(try await after.record(old).facts.isFarEndNotKept == false, "or there is nothing to find")

        try await after.store.runJobs(at: after.moment.store)
        #expect(try await after.records().values.map(\.facts.isFarEndNotKept) == [isListed, isListed])
        _ = await after.quit()
        #expect(try (flows.copiesOfBrowsersHost() == 0) == isListed)
        for bench in [before, after] {
            #expect(bench.core.counts.changesRefused == 0)
            #expect(bench.store.farEndsLeftOut == 0)
        }
    }

    /// The pipeline does right by what its provider can say, so nothing it hands over with that is refused.
    @Test(arguments: [true, false])
    func `a run that cannot read what the row knows loses no connection by it`(isListed: Bool) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let list = isListed ? Self.listed : Made.unrelated
        var before = try await Self.life(over: flows, list, readsSignatures: true)
        await before.appear(PipelineFlow(1, of: ToldLife.tool))
        await before.pass(20)
        _ = await before.quit()

        var after = try await Self.life(over: flows, list, readsSignatures: false, at: 60)
        let new = PipelineFlow(2, of: ToldLife.tool, at: 60, host: PipelineFlow.browsersHost)
        await after.appear(new)
        await after.pass(20)
        after.send(.ended(new.record(end: 80)), of: new)
        await after.pass(20)
        #expect(after.core.counts.farEndsKept.inSession == 1, "or the test shows nothing")
        let record = try await after.record(new)
        #expect(record.facts.isFarEndNotKept == isListed)
        #expect(record.facts.end?.time == Made.time(80))
        #expect(record.attribution.rootProgram?.signing.isKnown == true)
        #expect(after.store.farEndsLeftOut == (isListed ? 1 : 0))
        #expect(after.core.counts.changesRefused == 0)
        #expect(try (flows.copiesOfBrowsersHost() == 0) == isListed)
    }
}
