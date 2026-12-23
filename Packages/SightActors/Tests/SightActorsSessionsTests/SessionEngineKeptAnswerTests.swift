// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Two more ways a change of registry file reaches an answer of no session: one kept for a process that had exited,
// which is asked about and never worked out again (actors-and-agents §4, "End"), and one that rests on the process the
// system holds responsible too.

@Suite("Session engine: no session kept for a process that had exited at a change of registry file")
struct SessionEngineKeptAnswerTests {
    /// A tool under a shell, which exited, and what the shell ran before the tool and after its exit.
    struct Row: CustomTestStringConvertible {
        var name: String
        var before: [EngineProgram]
        var after: [EngineProgram] = []
        var staysInDoubt: Bool

        var testDescription: String {
            name
        }
    }

    static let rows = [
        Row(name: "a shell", before: [.shell], staysInDoubt: false),
        Row(name: "a shell in another's place", before: [.node, .shell], staysInDoubt: false),
        Row(name: "the agent, then a shell", before: [.otherAgent, .shell], staysInDoubt: true),
        Row(name: "the agent, running still", before: [.otherAgent], staysInDoubt: true),
        Row(name: "the agent, only after the exit", before: [.shell], after: [.otherAgent], staysInDoubt: true),
    ]

    @Test(arguments: rows)
    func `it is in doubt at once, and stays so only if the new file finds an agent above it`(row: Row) throws {
        var run = FirstFile()
        let shell = try run.world.start(600, #require(row.before.first))
        run.run()
        run.exec(shell, Array(row.before.dropFirst()))
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        run.world.exit(tool)
        run.run()
        run.exec(shell, row.after)
        let kept = try #require(run.engine.answer(for: tool))
        #expect(kept.attribution.session == nil && !kept.mayHaveLostSession)

        run.engine.replaceRecognizer(FirstFile.second)
        #expect(run.doubt(tool) == true)
        run.engine.settle()

        // It is never worked out again, so it names no session, whatever the new file finds.
        #expect(run.doubt(tool) == row.staysInDoubt)
        #expect(run.engine.answer(for: tool)?.attribution == kept.attribution)
    }

    @Test(arguments: [2, 1])
    func `it stays in doubt when a process above it was let go of`(exitedLimit: Int) {
        // With room for one exited record, the shell's goes when the tool exits: nothing says what the shell ran.
        var limits = SessionEngineLimits()
        limits.exitedLimit = exitedLimit
        var run = FirstFile(limits: limits)
        let shell = run.world.start(600, .shell)
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        run.world.exit(shell)
        run.run()
        run.world.exit(tool)
        run.run()
        #expect((run.engine.table.process(shell) == nil) == (exitedLimit == 1))
        #expect(run.doubt(tool) == false)
        run.change()
        #expect(run.doubt(tool) == (exitedLimit == 1))
    }

    @Test func `it is asked about though nothing runs, and at the next moment if the change came after a settle`() {
        for settles in [true, false] {
            var run = FirstFile()
            let tool = run.world.start(601, .curl)
            run.run()
            run.world.exit(tool)
            run.run()
            run.engine.replaceRecognizer(FirstFile.second)
            #expect(run.engine.news.isEmpty)
            #expect(run.doubt(tool) == true)
            if settles {
                run.engine.settle()
            } else {
                // Its first event does not end the moment; the settle at the moment's end does.
                run.world.start(610, .node)
                run.engine.apply(run.world.events[run.applied])
                run.applied += 1
                #expect(run.doubt(tool) == true)
                run.engine.settle()
            }
            #expect(run.doubt(tool) == false)
        }
    }

    @Test func `a doubt it had for another reason, or from a change before, is never ended`() {
        var run = FirstFile()
        let shell = run.world.start(600, .otherAgent)
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        run.exec(shell, [.shell])
        run.world.exit(tool)
        run.run()
        run.change()
        #expect(run.doubt(tool) == true)
        // The third file knows nothing the shell left; but the second one did.
        run.change(to: EngineRegistry.matcher(sequence: 3, other: false))
        #expect(run.doubt(tool) == true)

        var limits = SessionEngineLimits()
        limits.memoryCapacity = 2
        var full = FirstFile(limits: limits)
        for pid in Int32(700) ..< 703 {
            full.world.start(pid, .agent)
        }
        let dropped = full.world.start(710, .curl)
        full.run()
        full.world.exit(dropped)
        full.run()
        #expect(full.doubt(dropped) == true)
        full.change()
        #expect(full.doubt(dropped) == true)
    }

    @Test func `two changes before it is asked about are asked as one, about the file in use`() {
        var run = FirstFile()
        let shell = run.world.start(600, .otherAgent)
        let tool = run.world.start(601, .curl, parent: shell)
        run.run()
        run.exec(shell, [.shell])
        run.world.exit(tool)
        run.run()
        run.engine.replaceRecognizer(FirstFile.second)
        run.engine.replaceRecognizer(EngineRegistry.matcher(sequence: 3, other: false))
        run.engine.settle()
        #expect(run.doubt(tool) == false)
    }
}

@Suite("Session engine: no session after a change of registry file, and the process held responsible")
struct SessionEngineResponsibleDoubtTests {
    /// A tool of launchd's own that the system holds another process responsible for, and that other process.
    struct Tool {
        var run: FirstFile
        let responsible: ProcessKey
        let tool: ProcessKey

        init(responsible program: EngineProgram, unknownParent: Bool = false, exits: Bool = false) {
            var limits = SessionEngineLimits()
            limits.keptAfterExit = .seconds(5)
            run = FirstFile(limits: limits)
            responsible = run.world.start(500, program, unknownParent: unknownParent)
            tool = run.world.start(501, .curl, responsible: responsible)
            run.run()
            if exits {
                run.world.exit(tool)
                run.run()
            }
        }
    }

    @Test(arguments: [false, true])
    func `the programs the responsible process ran count as those above the process do`(exits: Bool) {
        var quiet = Tool(responsible: .shell, exits: exits)
        quiet.run.exec(quiet.responsible, [.node])
        quiet.run.change()
        #expect(quiet.run.doubt(quiet.tool) == false)

        var left = Tool(responsible: .otherAgent, exits: exits)
        left.run.exec(left.responsible, [.node])
        left.run.change()
        #expect(left.run.doubt(left.tool) == true)

        // What lies above the responsible process was not asked about.
        var stopped = Tool(responsible: .shell, unknownParent: true, exits: exits)
        stopped.run.change()
        #expect(stopped.run.doubt(stopped.tool) == true)
    }

    @Test func `of an agent held responsible that only the new file knows, one gone is in doubt`() {
        var running = Tool(responsible: .otherAgent)
        running.run.change()
        let session = engineRoot(running.responsible, EngineRegistry.otherAgent)
        #expect(running.run.engine.answer(for: running.tool)?.attribution.session == session)

        var gone = Tool(responsible: .otherAgent, exits: true)
        gone.run.change()
        #expect(gone.run.doubt(gone.tool) == true)
    }

    @Test(arguments: [false, true])
    func `one that could not be asked about leaves the doubt, for a process that ran before the change`(exits: Bool) {
        // It exited, and the table let it go, so nothing says what it was. The tool is the last process that started,
        // so its start is the very time the change is compared with.
        var gone = Tool(responsible: .shell)
        gone.run.world.exit(gone.responsible)
        gone.run.run()
        gone.run.world.tick(10)
        if exits {
            gone.run.world.exit(gone.tool)
        } else {
            gone.run.world.exec(gone.tool, .node)
        }
        gone.run.run()
        #expect(gone.run.engine.table.process(gone.responsible) == nil)
        #expect(gone.run.doubt(gone.tool) == false)
        gone.run.change()
        #expect(gone.run.engine.memory.latestStartBeforeChange == gone.tool.startMicroseconds)
        #expect(gone.run.doubt(gone.tool) == true)
        // One that started after the change was never read under the file before, so nothing was missed for it.
        gone.run.world.tick()
        let later = gone.run.world.start(511, .curl, responsible: gone.responsible)
        gone.run.run()
        #expect(gone.run.doubt(later) == false)
    }

    @Test(arguments: [false, true])
    func `one that reads as no older leaves the doubt, though the table holds it`(exits: Bool) {
        // The tool starts 5,000 microseconds after boot. A walk follows only a process that started before it.
        for (start, isAsked) in [(Int64(4999), true), (5000, false), (5001, false)] {
            var run = FirstFile()
            let responsible = ProcessKey(pid: 500, startMicroseconds: EngineWorld.boot + start)
            let tool = run.world.start(501, .curl, startedAt: 5000, responsible: responsible)
            run.world.start(500, .shell, startedAt: start)
            run.run()
            if exits {
                run.world.exit(tool)
                run.run()
            }
            #expect(run.doubt(tool) == false)
            run.change()
            #expect(run.engine.table.process(responsible) != nil)
            #expect(run.doubt(tool) == !isAsked)
        }
    }

    @Test(arguments: [false, true])
    func `one the walk left no link for leaves the doubt, though the table holds it`(exits: Bool) {
        // The hop to it is a link of the same budget as the walk to launchd, which the longer line uses up.
        let limit = LineageResolver<AgentMatcher>.depthLimit
        for (shells, isAsked) in [(limit - 1, true), (limit, false)] {
            var run = FirstFile()
            let responsible = run.world.start(500, .shell)
            var parent: ProcessKey?
            for step in 0 ..< shells {
                parent = run.world.start(Int32(1000 + step), .shell, parent: parent)
            }
            let tool = run.world.start(501, .curl, parent: parent, responsible: responsible)
            run.run()
            if exits {
                run.world.exit(tool)
                run.run()
            }
            #expect(run.engine.answer(for: tool)?.attribution.walkEnd == .launchd)
            #expect(run.doubt(tool) == false)
            run.change()
            #expect(run.engine.table.process(responsible) != nil)
            #expect(run.doubt(tool) == !isAsked)
        }
    }

    @Test func `a process responsible for itself, or launchd, leaves no doubt`() {
        var run = FirstFile()
        let own = ProcessKey(pid: 500, startMicroseconds: EngineWorld.boot + 5000)
        run.world.start(500, .terminal, startedAt: 5000, responsible: own)
        let daemon = run.world.start(501, .node, responsible: EngineWorld.launchd)
        run.run()
        run.change()
        #expect(run.doubt(own) == false)
        #expect(run.doubt(daemon) == false)
    }
}
