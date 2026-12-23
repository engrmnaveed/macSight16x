// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Measures what an answer of no session costs, before a change of registry file and after one, and what a change costs
/// for the answers kept of processes that had exited. It is only meaningful in a release build, so it runs only when
/// asked for:
///
///     SIGHT_MEASURE=doubt swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightActors --filter ChangeDoubtCostTests
///
/// The results are printed; the figures in docs/engineering/actors-and-agents.md §2 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "doubt"))
struct ChangeDoubtCostTests {
    /// 600 processes in no session, in chains of eight from launchd, each of which has left `left` programs.
    static func world(left: Int) -> (world: EngineWorld, leaves: [ProcessKey]) {
        var world = EngineWorld()
        var leaves: [ProcessKey] = []
        for chain in 0 ..< 75 {
            var parent: ProcessKey?
            for link in 0 ..< 8 {
                let key = world.start(Int32(1000 + chain * 8 + link), .platform("/bin/tool-0"), parent: parent)
                for program in 0 ..< left {
                    world.exec(key, .platform("/bin/tool-\(program + 1)"))
                }
                parent = key
            }
            leaves += parent.map { [$0] } ?? []
        }
        return (world, leaves)
    }

    @Test(arguments: [0, 1, 4])
    func `the cost of an answer of no session`(left: Int) {
        let (world, leaves) = Self.world(left: left)
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        let before = Self.nanoseconds(leaves, engine)
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        engine.settle()
        let after = Self.nanoseconds(leaves, engine)
        print("An answer of no session, 7 links, \(left) programs left: \(before) ns, after a change \(after) ns")
        #expect(!engine.doubts.values.contains(true))
    }

    /// What one answer takes, the median of eleven rounds, so that other work on the Mac moves it little.
    static func nanoseconds(_ keys: [ProcessKey], _ engine: Engine) -> Double {
        var memory = engine.memory
        let (table, resolver) = (engine.table, engine.resolver)
        var found = 0
        let rounds = (0 ..< 11).map { _ in
            ContinuousClock().measure {
                for _ in 0 ..< 200 {
                    for key in keys {
                        found += resolver.resolve(key, in: table, memory: &memory).session == nil ? 0 : 1
                    }
                }
            }
        }
        #expect(found == 0)
        return rounds.sorted()[5] / .nanoseconds(1) / Double(200 * keys.count)
    }

    @Test func `the cost of a change for the answers kept of 4,000 exited processes`() {
        var (world, leaves) = Self.world(left: 1)
        let running = world.records.count
        for index in 0 ..< 4000 {
            let tool = world.start(Int32(20000 + index), .curl, parent: leaves[index % leaves.count])
            world.exit(tool)
        }
        var engine = Engine.fixture()
        var applied = 0
        engine.run(world, from: &applied)
        var asked = engine
        let whole = ContinuousClock().measure {
            asked.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
            asked.settle()
        }
        engine.replaceRecognizer(EngineRegistry.matcher(sequence: 2))
        let asking = ContinuousClock().measure { engine.askKeptAnswers() }
        print("A change over \(running) running and 4,000 exited processes: \(whole), of it asking \(asking)")
        #expect(!asked.doubts.values.contains(true))
    }
}
