// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Actors and processes: one row each, and what a later reference may teach it (store.md §15.7).
struct FlowStoreWhoTests {
    // MARK: - Actors

    @Test func `one actor per key, with one identifier for good`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let process = try Made.process(4242)
        let cut = try #require(ObservedString.stored("/Applications/Example.app", truncated: true))
        let actors: [AttributedActor] = [
            .app(bundlePath: ObservedString("/Applications/Example.app")),
            .app(bundlePath: ObservedString("/Applications/Example.app")),
            .app(bundlePath: cut),
            .program(path: ObservedString("/Applications/Example.app")),
            .system, .system, .notKnown(.notReported), .notKnown(.notCovered),
        ]
        try await fixture.store.write(FlowBatch(changes: actors.enumerated().map { number, actor in
            try MadeFlow(UInt8(number + 1), Made.attribution(of: actor, process: process)).opened(fixture.looks)
        }))
        let ids = try await fixture.records().map(\.actorID)
        #expect(ids[0] == ids[1])
        #expect(ids[4] == ids[5])
        #expect(Set(ids).count == 6)
        #expect(try await fixture.rows("SELECT count(*) FROM actor") == [["6"]])

        let reopened = FlowStore(database: fixture.flows.database)
        try await reopened.scrubFarEnds(of: Made.unrelated)
        try await reopened.write(FlowBatch(changes: [MadeFlow(20).opened(fixture.looks)]))
        #expect(try await fixture.records().last?.actorID == ids[0])
    }

    @Test func `a registry agent's name and kind follow the registry, and its sessions' kind follows it`(
    ) async throws {
        // What the registry says, and the name every record of the agent then reads by.
        struct Step {
            let kind: SessionKind
            let name: String?
            let stored: String?
        }
        let fixture = try await FlowStoreFixture.make()
        let process = try Made.process(4242)
        let steps = [
            Step(kind: .agent, name: nil, stored: nil),
            Step(kind: .agent, name: "Example Agent", stored: "Example Agent"),
            Step(kind: .agent, name: nil, stored: "Example Agent"),
            Step(kind: .bot, name: "Example Bot", stored: "Example Bot"),
            Step(kind: .bot, name: nil, stored: "Example Bot"),
        ]
        for (number, step) in steps.enumerated() {
            let attribution = try Made.agent(
                process: process,
                kind: step.kind,
                registryName: step.name.map { ObservedString($0) }
            )
            try await fixture.write(MadeFlow(UInt8(number + 1), attribution).opened(fixture.looks))
            let records = try await fixture.records()
            let actors = Set(records.map(\.attribution.actor))
            #expect(actors.map { $0.fallbackName?.text.untrusted } == [step.stored], "\(number)")
            #expect(actors.map(\.kind) == [step.kind == .bot ? .bot : .agent], "\(number)")
            let session = try #require(records.last?.sessionID)
            #expect(try await fixture.store.session(session)?.session.kind == step.kind)
        }
        #expect(try await fixture.rows("SELECT count(*) FROM actor") == [["1"]])
    }

    /// The table holds an app to its first name and kind, whatever its row is asked to become.
    @Test func `an app or a program keeps the name and the kind its key first gave it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let key = Made.appKey()
        let names = ["Example", "Another name"]
        for (number, name) in names.enumerated() {
            let actor = try FlowActor(
                key: key,
                kind: number == 0 ? .app : .possibleAgent,
                fallbackName: ActorFallbackName(text: ObservedString(name), isTruncated: false)
            )
            let attribution = try FlowAttribution(
                process: Made.process(4242),
                actor: actor,
                rootProgram: nil,
                strength: .observed,
                chainComplete: nil,
                rootRunning: nil,
                joinFlags: [],
                tool: .subjectItself
            )
            try await fixture.write(MadeFlow(UInt8(number + 1), attribution).opened(fixture.looks))
        }
        #expect(try await fixture.rows("SELECT name, kind FROM actor") == [["Example", "0"]])
    }

    // MARK: - Processes

    @Test func `a process is one row, whose first connection gives its actor, and learns what it did not know`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let known = try Made.process(4242)
        let bare = try Made.bareProcess(4242, reason: .notCovered)
        try await fixture.write(MadeFlow.seen(1, at: 20, Made.app(process: bare)).opened(fixture.looks))
        #expect(try await fixture.records()[0].attribution.process == bare)

        let other = try Made.app("/Applications/Other.app", process: known)
        try await fixture.write(MadeFlow.seen(2, at: 10, other).opened(fixture.looks))
        #expect(try await fixture.records().map(\.attribution.process) == [known, known])
        #expect(try await fixture.rows("""
        SELECT actor.name, process.first_seen FROM process JOIN actor ON actor.id = process.actor
        """) == [["Example", "10.0"]])

        let renamed = try Made.app(process: Made.process(4242, name: "another-name"))
        try await fixture.write(
            MadeFlow(3, renamed).opened(fixture.looks),
            MadeFlow(4, Made.app(process: bare)).opened(fixture.looks)
        )
        #expect(try await fixture.records().allSatisfy { $0.attribution.process == known }, "a known fact stays")
    }

    @Test func `each fact of a process is learned on its own`() async throws {
        let known = try Made.process(4242)
        let bare = try Made.bareProcess(4242)
        func with(
            path: Bool = false, name: Bool = false, signing: Bool = false, parent: Bool = false, account: Bool = false
        ) throws -> FlowProcess {
            try FlowProcess(
                key: known.key,
                path: path ? known.path : bare.path,
                name: name ? known.name : bare.name,
                signing: signing ? known.signing : bare.signing,
                parent: parent ? known.parent : bare.parent,
                account: account ? known.account : bare.account
            )
        }
        let cases = try [
            with(path: true), with(name: true), with(signing: true), with(parent: true), with(account: true),
        ]
        for process in cases {
            let fixture = try await FlowStoreFixture.make()
            try await fixture.write(
                MadeFlow(1, Made.app(process: bare)).opened(fixture.looks),
                MadeFlow(2, Made.app(process: process)).opened(fixture.looks)
            )
            #expect(try await fixture.records().map(\.attribution.process) == [process, process])
        }
    }

    /// Whose account a process belongs to is learned once. Another reason for not knowing it is no knowledge, so the
    /// first one stays too.
    @Test func `a known account of a process never changes, and one that is not known is learned`() async throws {
        let accounts: [FlowFact<FlowAccount>] = [
            .known(.person), .known(.another), .unknown(.notCovered), .unknown(.notReported),
        ]
        let fixture = try await FlowStoreFixture.make()
        var pid: Int32 = 5000
        for first in accounts {
            for later in accounts {
                pid += 1
                let process = try Made.process(pid)
                for (number, account) in [first, later].enumerated() {
                    let told = try FlowProcess(
                        key: process.key, path: process.path, name: process.name, signing: process.signing,
                        parent: process.parent, account: account
                    )
                    let flow = try MadeFlow(UInt8((pid - 5000) * 2) + UInt8(number), Made.app(process: told))
                    try await fixture.write(flow.opened(fixture.looks))
                }
                let stored = try await fixture.records().compactMap(\.attribution.process)
                    .filter { $0.key == process.key }.map(\.account)
                let kept = first.isKnown || !later.isKnown ? first : later
                #expect(stored == [kept, kept], "\(first), then \(later)")
            }
        }
    }

    @Test func `an exit is written once, and only an exact one replaces one that was not`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(MadeFlow.seen(1, at: 5).opened(fixture.looks))
        func exit(_ pid: Int32, at time: Double, isExact: Bool) throws -> FlowProcessExit {
            try FlowProcessExit(process: Made.processKey(pid), time: Made.time(time), isExact: isExact)
        }
        let steps: [(FlowProcessExit, [String])] = try [
            (exit(4243, at: 6, isExact: true), ["NULL", "NULL"]),
            (exit(4242, at: 30, isExact: false), ["30.0", "0"]),
            (exit(4242, at: 40, isExact: false), ["30.0", "0"]),
            (exit(4242, at: 28, isExact: true), ["28.0", "1"]),
            (exit(4242, at: 50, isExact: true), ["28.0", "1"]),
        ]
        for (number, (exit, stored)) in steps.enumerated() {
            try await fixture.store.write(FlowBatch(exits: [exit]))
            #expect(try await fixture.rows("SELECT exit_time, exit_exact FROM process") == [stored], "\(number)")
        }
    }

    @Test func `an exit before the process was first seen is moved to that sighting and is not exact`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let exit = try FlowProcessExit(process: Made.processKey(4242), time: Made.time(3), isExact: true)
        try await fixture.store.write(FlowBatch(changes: [MadeFlow().opened(fixture.looks)], exits: [exit]))
        #expect(try await fixture.rows("SELECT exit_time, exit_exact FROM process") == [["5.0", "0"]])
    }
}
