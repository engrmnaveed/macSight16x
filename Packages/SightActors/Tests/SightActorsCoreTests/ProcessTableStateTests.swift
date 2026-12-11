// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// What a process table keeps of a stream, by rule: running processes, exits for a while and while named as a
/// parent, at most so many exits, and a resync applied whole.
struct ProcessTableStateTests {
    static func at(_ seconds: TimeInterval) -> Date {
        Sample.seen.addingTimeInterval(seconds)
    }

    static func key(_ pid: Int32, started: Int64 = 1) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: Sample.parent.startMicroseconds + started)
    }

    static func running(_ key: ProcessKey, parent: ProcessKey? = nil, last: TimeInterval) -> ObservedProcess {
        var process = Sample.ownProcess
        process.key = key
        process.parent = parent.map { .known($0) } ?? .unknown(.notReported)
        process.firstSeen = at(0)
        process.lastSeen = at(last)
        return process
    }

    static func gone(_ process: ObservedProcess, at exit: TimeInterval) -> ObservedProcess {
        Sample.exited(process, at: at(exit), isExact: false)
    }

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason = .notRunning) -> ProcessEvent {
        .gap(ObservationGap(from: at(from), to: at(to), reason: reason)!)
    }

    static let root = key(100)
    static let shell = key(200, started: 2)
    static let tool = key(300, started: 3)

    // MARK: - Running and exited

    @Test func `the table holds what the stream reports, found by its whole key`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        table.apply(.appeared(shell))
        var changed = shell
        changed.executablePath = .known(ObservedString("/opt/example/bin/example-tool"))
        changed.lastSeen = Self.at(5)
        table.apply(.changed(changed))

        #expect(table.process(Self.shell) == changed)
        #expect(table.isRunning(Self.shell))
        #expect(table.process(ProcessKey(pid: 200, startMicroseconds: 7)) == nil)
        #expect(table.count == 1)
        #expect(table.runningCount == 1)
        #expect(table.latest == Self.at(5))
    }

    @Test func `an exited record is kept for the time after exit, then let go and returned`() {
        var table = ProcessTableState()
        let tool = Self.running(Self.tool, last: 0)
        table.apply(.appeared(tool))
        let final = Self.gone(tool, at: 5)
        #expect(table.apply(.exited(final)).isEmpty)
        #expect(table.process(Self.tool) == final)
        #expect(!table.isRunning(Self.tool))

        // Still kept a moment before the minute is up.
        #expect(table.apply(Self.gap(5, 64.9)).isEmpty)
        #expect(table.exitedCount == 1)
        // A minute after its exit, nothing names it: let go.
        #expect(table.apply(Self.gap(64.9, 65)) == [Self.tool])
        #expect(table.process(Self.tool) == nil)
        #expect(table.isEmpty)
    }

    @Test func `an exited parent is kept while a record names it, then let go after the record`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        table.apply(.appeared(shell))
        table.apply(.appeared(tool))
        table.apply(.exited(Self.gone(shell, at: 5)))

        // Long after the shell's exit, its running child still names it.
        #expect(table.apply(Self.gap(5, 600)).isEmpty)
        #expect(table.process(Self.shell) != nil)

        // The child exits: kept its own minute, and the shell with it.
        #expect(table.apply(.exited(Self.gone(tool, at: 610))).isEmpty)
        #expect(table.apply(Self.gap(610, 669)).isEmpty)
        #expect(table.process(Self.shell) != nil)
        // Then both go, the child first.
        #expect(table.apply(Self.gap(669, 670)) == [Self.tool, Self.shell])
        #expect(table.isEmpty)
    }

    @Test func `a chain of exited parents stays whole while a running process is at its foot`() {
        var table = ProcessTableState()
        var parent: ProcessKey?
        var chain: [ObservedProcess] = []
        for index in 0 ..< 6 {
            let key = Self.key(Int32(100 + index), started: Int64(index + 1))
            let process = Self.running(key, parent: parent, last: Double(index))
            table.apply(.appeared(process))
            chain.append(process)
            parent = key
        }
        for process in chain.dropLast() {
            table.apply(.exited(Self.gone(process, at: 10)))
        }
        #expect(table.apply(Self.gap(10, 1000)).isEmpty)
        #expect(table.count == 6)
        #expect(table.exitedCount == 5)
    }

    @Test func `a record its owner still needs is kept until the owner lets it go`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, last: 0)
        table.apply(.appeared(shell))
        table.apply(.exited(Self.gone(shell, at: 5)))
        // The owner still needs the shell: a child it holds back (over a provider's limit) names it.
        #expect(table.hold([Self.shell]).isEmpty)
        #expect(table.apply(Self.gap(5, 600)).isEmpty)
        #expect(table.process(Self.shell) != nil)
        // Saying the same again changes nothing; saying none lets the shell go.
        #expect(table.hold([Self.shell, Self.shell]).isEmpty)
        #expect(table.hold([]) == [Self.shell])
        #expect(table.isEmpty)
    }

    @Test func `an owner can add to what it holds without saying it all again, and lets it go by saying it all`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, last: 0)
        for process in [shell, tool] {
            table.apply(.appeared(process))
            table.apply(.exited(Self.gone(process, at: 5)))
        }
        #expect(table.hold([Self.shell]).isEmpty)
        // Adding the tool keeps the shell held too.
        #expect(table.holdToo([Self.tool, Self.tool]).isEmpty)
        #expect(table.apply(Self.gap(5, 600)).isEmpty)
        #expect(table.process(Self.shell) != nil && table.process(Self.tool) != nil)
        // Saying it all again replaces what was added: only the shell stays.
        #expect(table.hold([Self.shell]) == [Self.tool])
        #expect(table.hold([]) == [Self.shell])
        #expect(table.isEmpty)
    }

    @Test func `an exit added to what the owner holds while it waits, unnamed, for the next moment is kept`() {
        var table = ProcessTableState()
        let shell = Self.running(Self.shell, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        table.apply(.appeared(shell))
        table.apply(.appeared(tool))
        table.apply(.exited(Self.gone(shell, at: 5)))
        // At 70 s the shell's minute is up, but the running tool names it: it is held past its time.
        var named = tool
        named.lastSeen = Self.at(70)
        #expect(table.apply(.changed(named)).isEmpty)
        #expect(table.process(Self.shell) != nil)
        // In the same moment the tool's record stops naming it: it waits, unnamed, for the next moment.
        var unnamed = named
        unnamed.parent = .unknown(.notReported)
        #expect(table.apply(.changed(unnamed)).isEmpty)
        // The owner adds the shell to what it holds, then the next moment begins.
        #expect(table.holdToo([Self.shell]).isEmpty)
        var later = unnamed
        later.lastSeen = Self.at(75)
        #expect(table.apply(.changed(later)).isEmpty)
        #expect(table.process(Self.shell) != nil, "an exit the owner holds is kept")
        // Saying it all again without the shell lets it go.
        #expect(table.hold([]) == [Self.shell])
    }

    @Test func `past the limit, the exit that came first is let go and counted, even one still named`() {
        var table = ProcessTableState(exitedLimit: 2)
        let shell = Self.running(Self.shell, last: 0)
        let child = Self.running(Self.key(400, started: 4), parent: Self.shell, last: 0)
        let tool = Self.running(Self.tool, last: 0)
        let other = Self.running(Self.key(500, started: 5), last: 0)
        for process in [shell, child, tool, other] {
            table.apply(.appeared(process))
        }
        table.apply(.exited(Self.gone(shell, at: 1)))
        table.apply(.exited(Self.gone(tool, at: 2)))
        #expect(table.exitsDroppedAtLimit == 0)

        // A third exit: the shell's came first, and goes though its child still names it.
        #expect(table.apply(.exited(Self.gone(other, at: 3))) == [Self.shell])
        #expect(table.exitsDroppedAtLimit == 1)
        #expect(table.exitedCount == 2)
        #expect(table.process(Self.shell) == nil)
        #expect(table.isRunning(child.key))
    }

    @Test func `the default limits are 4,096 exits kept for a minute`() {
        #expect(ProcessTableState.defaultExitedLimit == 4096)
        #expect(ProcessTableState.defaultKeptAfterExit == .seconds(60))
        var table = ProcessTableState()
        var released: [ProcessKey] = []
        for index in 0 ..< 5000 {
            let key = Self.key(Int32(1000 + index), started: Int64(index + 1))
            let moment = Double(index) / 1000
            table.apply(.appeared(Self.running(key, last: moment)))
            released += table.apply(.exited(Self.gone(Self.running(key, last: moment), at: moment)))
        }
        #expect(table.exitedCount == 4096)
        #expect(table.exitsDroppedAtLimit == 904)
        #expect(released.count == 904)
        #expect(released.first == Self.key(1000, started: 1))
    }

    @Test func `a limit below one is one, and a time below zero is zero`() {
        let table = ProcessTableState(exitedLimit: 0, keptAfterExit: .seconds(-5))
        #expect(table.exitedLimit == 1)
        #expect(table.keptAfterExit == .zero)
    }

    @Test func `a pid that goes to a new process keeps both records apart`() {
        var table = ProcessTableState()
        let old = Self.running(Self.tool, last: 0)
        let new = Self.running(Self.key(300, started: 9_000_000), last: 10)
        table.apply(.appeared(old))
        table.apply(.exited(Self.gone(old, at: 10)))
        table.apply(.appeared(new))

        #expect(table.process(Self.tool)?.exit != nil)
        #expect(table.isRunning(new.key))
        #expect(table.count == 2)
    }

    @Test func `nothing reported for a process after its exit brings it back`() {
        var table = ProcessTableState()
        let tool = Self.running(Self.tool, last: 0)
        let final = Self.gone(tool, at: 5)
        table.apply(.appeared(tool))
        table.apply(.exited(final))
        table.apply(.appeared(Self.running(Self.tool, last: 6)))
        table.apply(.changed(Self.running(Self.tool, last: 7)))
        table.apply(.exited(Self.gone(tool, at: 8)))

        #expect(table.process(Self.tool) == final)
    }

    // MARK: - Resync

    @Test func `a resync is applied whole at its marker, and what it left out exited inside its gap`() {
        var table = ProcessTableState()
        let root = Self.running(Self.root, last: 0)
        let shell = Self.running(Self.shell, parent: Self.root, last: 0)
        let tool = Self.running(Self.tool, parent: Self.shell, last: 0)
        for process in [root, shell, tool] {
            table.apply(.appeared(process))
        }
        let late = Self.running(Self.key(400, started: 4), parent: Self.shell, last: 20)
        table.apply(Self.gap(0, 20, .subscriberFellBehind))
        table.apply(.appeared(Self.running(Self.root, last: 20)))
        table.apply(.exited(Self.gone(shell, at: 12)))
        table.apply(.appeared(late))
        #expect(table.isResynchronizing)
        // Nothing has moved yet.
        #expect(table.isRunning(Self.shell))
        #expect(table.process(late.key) == nil)

        table.apply(.resynchronized)
        #expect(!table.isResynchronizing)
        #expect(table.process(Self.root)?.lastSeen == Self.at(20))
        #expect(table.process(Self.shell)?.exit == ProcessExit(time: Self.at(12), isExact: false))
        #expect(table.process(Self.tool)?.exit == ProcessExit(time: Self.at(20), isExact: false))
        #expect(table.process(Self.tool)?.lastSeen == Self.at(0))
        #expect(table.isRunning(late.key))
    }

    @Test func `a second fall behind voids the resync under way`() {
        var table = ProcessTableState()
        let root = Self.running(Self.root, last: 0)
        let tool = Self.running(Self.tool, last: 0)
        table.apply(.appeared(root))
        table.apply(.appeared(tool))
        table.apply(Self.gap(0, 10, .subscriberFellBehind))
        table.apply(.appeared(Self.running(Self.root, last: 10)))
        table.apply(Self.gap(10, 20, .subscriberFellBehind))
        table.apply(.appeared(Self.running(Self.tool, last: 20)))
        table.apply(.resynchronized)

        #expect(table.process(Self.root)?.exit == ProcessExit(time: Self.at(20), isExact: false))
        #expect(table.isRunning(Self.tool))
        #expect(table.latest == Self.at(20))
    }

    @Test func `a gap the provider itself lost changes nothing but the time`() {
        var table = ProcessTableState()
        let tool = Self.running(Self.tool, last: 0)
        table.apply(.appeared(tool))
        table.apply(Self.gap(0, 30, .fellBehind))
        #expect(table.isRunning(Self.tool))
        #expect(table.latest == Self.at(30))
        #expect(!table.isResynchronizing)
    }

    // MARK: - Read by the resolver

    @Test func `the resolver walks through an exited parent the table keeps`() {
        var table = ProcessTableState()
        let agentKey = Tree.key(600, at: 20)
        let toolKey = Tree.key(601, at: 21)
        var agent = Self.running(agentKey, parent: Tree.launchd, last: 0)
        agent.executablePath = Program.agent.path
        agent.signing = Program.agent.signing
        agent.workingDirectory = .unknown(.notReported)
        var tool = Self.running(toolKey, parent: agentKey, last: 0)
        tool.executablePath = Program.curl.path
        tool.signing = Program.curl.signing
        table.apply(.appeared(agent))
        table.apply(.appeared(tool))
        table.apply(.exited(Self.gone(agent, at: 5)))
        table.apply(Self.gap(5, 600))

        var memory = AttributionMemory()
        let answer = Fixture.resolver.resolve(toolKey, in: table, memory: &memory)
        #expect(answer.actor == Fixture.session(agentKey))
        #expect(!table.isRunning(agentKey))
    }
}
