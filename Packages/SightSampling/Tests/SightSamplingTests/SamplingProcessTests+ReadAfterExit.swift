// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

// The keys read alive after their exit are the pass's own memory, which no outcome shows.
@testable import SightSampling
import Testing

/// A key the stream reported as exited, read alive again: two reads of a zombie can disagree.
extension SamplingProcessTests {
    @Test func `a key the table holds as exited is never reported again: it is counted instead`() {
        // The review's S1: a reading says gone, and the same key is read alive at the next look.
        var run = Run()
        let tool = Fixture.facts(Self.tool)
        run.look(0, Fixture.findings([tool]))
        let gone = LookFindings(
            processes: .success(ProcessList(
                processes: [ProcessReading(pid: 101, facts: .failure(.gone))],
                isComplete: true
            )),
            signing: [:],
            sockets: [:]
        )
        #expect(run.look(5, gone).processEvents.map(\.summary) == ["exited 101"])
        let again = run.look(10, Fixture.findings([tool], sockets: [Self.tool: .complete([Fixture.connected(1)])]))
        #expect(again.processEvents.isEmpty)
        #expect(again.connectionEvents.isEmpty)
        #expect(again.counts?.processesReadAfterExit == 1)
        #expect(run.state.runningProcesses.isEmpty)
        #expect(run.violations.isEmpty)
    }

    @Test func `a key read alive after its exit stays unreported once the table's exit limit has let its record go`() {
        // The table keeps at most `exitedLimit` exits; the pass remembers on its own what it read alive after an exit.
        var run = Run(table: ProcessTableState(exitedLimit: 1))
        let tool = Fixture.facts(Self.tool)
        let shell = Fixture.facts(Self.shell)
        let other = Fixture.facts(Fixture.key(102, started: 12))
        run.look(0, Fixture.findings([shell, tool, other]))
        let gone = LookFindings(
            processes: .success(ProcessList(
                processes: [
                    ProcessReading(pid: 100, facts: .success(shell)),
                    ProcessReading(pid: 101, facts: .failure(.gone)),
                    ProcessReading(pid: 102, facts: .success(other)),
                ],
                isComplete: true
            )),
            signing: [:],
            sockets: [Self.shell: .complete([]), other.key: .complete([])]
        )
        #expect(run.look(5, gone).processEvents.map(\.summary) == ["exited 101"])
        #expect(run.look(10, Fixture.findings([shell, tool, other])).counts?.processesReadAfterExit == 1)
        // Another exit takes the table's one place.
        #expect(run.look(15, Fixture.findings([shell, tool])).processEvents.map(\.summary) == ["exited 102"])
        #expect(run.state.table.process(Self.tool) == nil)
        let again = run.look(20, Fixture.findings([shell, tool]))
        #expect(again.processEvents.isEmpty)
        #expect(again.counts?.processesReadAfterExit == 1)
        #expect(run.violations.isEmpty)
    }

    @Test func `an exit is not let go in a look that cannot tell whether the process is still there`() {
        // Found in 3,000 generated worlds: the gone reading, a long sleep, then a list cut at its cap that leaves the
        // process out in the look where its exit would expire; the next look reads it alive.
        var run = Run()
        let tool = Fixture.facts(Self.tool)
        let shell = Fixture.facts(Self.shell)
        run.look(0, Fixture.findings([shell, tool]))
        let gone = LookFindings(
            processes: .success(ProcessList(
                processes: [
                    ProcessReading(pid: 100, facts: .success(shell)),
                    ProcessReading(pid: 101, facts: .failure(.gone)),
                ],
                isComplete: true
            )),
            signing: [:],
            sockets: [Self.shell: .complete([])]
        )
        #expect(run.look(5, gone).processEvents.map(\.summary) == ["exited 101"])
        let capped = LookFindings(processes: Fixture.list([shell], complete: false), signing: [:], sockets: [:])
        run.look(300, capped, causes: .wokeLate)
        #expect(run.state.table.process(Self.tool)?.exit != nil)
        let alive = run.look(305, Fixture.findings([shell, tool]))
        #expect(!alive.processEvents.contains { $0.summary == "appeared 101" })
        #expect(alive.counts?.processesReadAfterExit == 1)
        // A complete list without it shows it gone for good, and its exit goes.
        run.look(310, Fixture.findings([shell]))
        run.look(400, Fixture.findings([shell]))
        #expect(run.state.table.process(Self.tool) == nil)
        #expect(run.violations.isEmpty)
    }

    @Test func `the keys read alive after their exit are forgotten once a whole list shows the pid free or reused`() {
        var run = Run()
        let tool = Fixture.facts(Self.tool)
        let shell = Fixture.facts(Self.shell)
        run.look(0, Fixture.findings([shell, tool]))
        let gone = LookFindings(
            processes: .success(ProcessList(
                processes: [
                    ProcessReading(pid: 100, facts: .success(shell)),
                    ProcessReading(pid: 101, facts: .failure(.gone)),
                ],
                isComplete: true
            )),
            signing: [:],
            sockets: [Self.shell: .complete([])]
        )
        run.look(5, gone)
        run.look(10, Fixture.findings([shell, tool]))
        #expect(run.state.readAfterExit == [Self.tool])
        // A list cut at its cap that leaves it out cannot tell: still remembered.
        run.look(15, LookFindings(processes: Fixture.list([shell], complete: false), signing: [:], sockets: [:]))
        #expect(run.state.readAfterExit == [Self.tool])
        // A whole list without its pid: forgotten.
        run.look(20, Fixture.findings([shell]))
        #expect(run.state.readAfterExit.isEmpty)

        // And a whole list with its pid under another key.
        var again = Run()
        again.look(0, Fixture.findings([shell, tool]))
        again.look(5, gone)
        again.look(10, Fixture.findings([shell, tool]))
        #expect(again.state.readAfterExit == [Self.tool])
        again.look(15, Fixture.findings([shell, Fixture.facts(Fixture.key(101, started: 50))]))
        #expect(again.state.readAfterExit.isEmpty)
        #expect(run.violations.isEmpty)
        #expect(again.violations.isEmpty)
    }
}
