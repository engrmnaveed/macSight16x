// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// A stated limit of the signature added to a session found by its program's path (actors-and-agents §4, "The root's
// program"): a process can come to run another file at the same path with no record saying so, and the signature read
// next is then taken for the first file's. These tests hold what the engine does there, so that a change of it shows.

@Suite("Session engine: another file at the path of a root whose signature was not read")
struct SessionRootSignatureLimitTests {
    typealias Unread = SessionRootSignatureTests.Unread
    static let otherFile = SessionRootSignatureTests.otherFile

    /// How the root comes to run the other file with nothing told of it.
    enum Unseen: CaseIterable {
        /// Run in place. The stream has no event for a run, only for a fact that changed, and none did: so it is under
        /// a provider that sees every run too. A process that left for another path and came back between two looks
        /// reads the same.
        case inPlace
        /// It left for a shell and came back, inside a gap.
        case insideAGap
    }

    @Test(arguments: Unseen.allCases)
    func `the limit: a second file at the path that no record tells of gives the session its signature`(how: Unseen) {
        var fixture = Unread()
        if how == .insideAGap {
            fixture.loseAMoment()
        }
        fixture.run.exec(fixture.agent, [Self.otherFile])

        #expect(fixture.programs == [Self.otherFile.ofASession])
        #expect(fixture.run.engine.table.past(of: fixture.agent) == .nothingLeft, "The table was told of none.")
    }

    @Test func `a run in place that changes no fact is no event a provider may send`() {
        var world = EngineWorld()
        let agent = world.start(700, EngineProgram.pathAgent.unread)
        world.events.append(.resynchronized)
        world.tick()
        world.exec(agent, EngineProgram.pathAgent.unread)

        let rules = ProcessStreamAudit.violations(
            in: world.events, capabilities: .demo, personUserID: 501, finished: false
        ).map(\.rule)
        #expect(rules == [.heartbeat])
    }

    @Test func `where path and signature come in one record, a second file at the path is another program`() {
        // What closes the limit: a provider that gives both at once for each program.
        var run = FirstFile.whole()
        let agent = run.world.start(700, .shell)
        run.run()
        run.exec(agent, [.pathAgent, Self.otherFile])
        let root = engineRoot(agent, EngineRegistry.pathAgent, rule: .executablePath)

        #expect(run.engine.sessions[root]?.rootProgram == EngineProgram.pathAgent.ofASession)
        #expect(run.engine.table.past(of: agent).programs.count == 2)
    }
}

private extension SessionRootSignatureTests.Unread {
    /// The subscriber falls behind for a moment, in which the root leaves its program and comes back to the path. The
    /// resync shows it as it was.
    mutating func loseAMoment() {
        let from = run.world.time
        run.world.exec(agent, .shell)
        run.world.tick()
        run.world.exec(agent, EngineProgram.pathAgent.unread)
        run.world.events.removeSubrange(run.applied...)
        run.world.events.append(.gap(ObservationGap(from: from, to: run.world.time, reason: .subscriberFellBehind)!))
        for key in [agent, tool] {
            run.world.events.append(.appeared(run.world.records[key]!))
        }
        run.world.events.append(.resynchronized)
        run.world.tick()
    }
}
