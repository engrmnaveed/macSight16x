// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// The process side of the pass: what each look reports, and what it does not claim.
struct SamplingProcessTests {
    static let shell = Fixture.key(100, started: 10)
    static let tool = Fixture.key(101, started: 11)
    static let child = Fixture.key(102, started: 12)

    static var family: [ProcessFacts] {
        [
            Fixture.facts(child, parent: tool, program: "example-child"),
            Fixture.facts(tool, parent: shell),
            Fixture.facts(shell, program: "example-shell"),
        ]
    }

    @Test func `the first look reports every process, ancestors first, at its one moment`() {
        var run = Run()
        let outcome = run.look(0, Fixture.findings(Self.family))
        #expect(outcome.processEvents.map(\.summary) == ["appeared 100", "appeared 101", "appeared 102"])
        for case let .appeared(process) in outcome.processEvents {
            #expect(process.firstSeen == Fixture.at(0))
            #expect(process.lastSeen == Fixture.at(0))
            #expect(process.source == .sampling)
            #expect(process.responsible == .unknown(.notCovered))
        }
        #expect(run.violations.isEmpty)
    }

    @Test func `a look that finds nothing new reports nothing: no heartbeats`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        let quiet = run.look(5, Fixture.findings(Self.family))
        #expect(quiet.processEvents.isEmpty)
        #expect(quiet.isCompleted)
        #expect(run.state.runningProcesses.allSatisfy { $0.lastSeen == Fixture.at(5) })
    }

    @Test func `a program replaced is a change at the look's moment; the parent stays as first reported`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        var execed = Self.family
        // The tool runs another program, and its parent now reads as launchd: the record keeps the shell.
        execed[1] = Fixture.facts(Self.tool, parent: Fixture.launchd, program: "example-other")
        let outcome = run.look(5, Fixture.findings(execed))
        #expect(outcome.processEvents.map(\.summary) == ["changed 101"])
        guard case let .changed(record) = outcome.processEvents.first else { return }
        #expect(record.executablePath == Fixture.path("example-other"))
        #expect(record.parent == .known(Self.shell))
        #expect(record.firstSeen == Fixture.at(0))
        #expect(record.lastSeen == Fixture.at(5))
        #expect(run.violations.isEmpty)
    }

    @Test func `a parent that exits before its children is reported first, and kept while they name it`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        // The shell and the tool exit; the child is handed to launchd but keeps its first parent.
        let outcome = run.look(5, Fixture.findings([Fixture.facts(Self.child, parent: Fixture.launchd)]))
        #expect(outcome.processEvents.map(\.summary) == ["exited 100", "exited 101", "changed 102"])
        guard case let .exited(shell) = outcome.processEvents.first else { return }
        #expect(shell.exit == ProcessExit(time: Fixture.at(5), isExact: false))
        #expect(shell.lastSeen == Fixture.at(0))
        run.look(500, Fixture.findings([Fixture.facts(Self.child, parent: Fixture.launchd)]))
        #expect(run.state.table.process(Self.shell)?.exit != nil)
        #expect(run.state.table.process(Self.tool)?.exit != nil)
        #expect(run.violations.isEmpty)
    }

    @Test func `a reused pid is the old process's exit, then the new process's report, in one look`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        let reused = Fixture.key(102, started: 40)
        var next = Self.family
        next[0] = Fixture.facts(reused, parent: Self.tool, program: "example-new")
        let outcome = run.look(5, Fixture.findings(next))
        #expect(outcome.processEvents.map(\.summary) == ["exited 102", "appeared 102"])
        #expect(run.state.runningProcesses.map(\.key).contains(reused))
        #expect(run.violations.isEmpty)
    }

    @Test func `a process that exits while the look reads it is found gone`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        var readings = Self.family.map { ProcessReading(pid: $0.key.pid, facts: .success($0)) }
        readings[0] = ProcessReading(pid: 102, facts: .failure(.gone))
        let found = LookFindings(
            processes: .success(ProcessList(processes: readings, isComplete: true)),
            signing: [:],
            sockets: [:]
        )
        #expect(run.look(5, found).processEvents.map(\.summary) == ["exited 102"])
        #expect(run.violations.isEmpty)
    }

    @Test func `a process the look could not read stays as it was, its facts ageing, until a look finds it gone`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        var readings = Self.family.map { ProcessReading(pid: $0.key.pid, facts: .success($0)) }
        readings[0] = ProcessReading(pid: 102, facts: .failure(.refused))
        let refused = LookFindings(
            processes: .success(ProcessList(processes: readings, isComplete: true)),
            signing: [:],
            sockets: [:]
        )
        let unread = run.look(5, refused)
        #expect(unread.processEvents.isEmpty)
        #expect(unread.counts?.unidentifiedProcesses == 1)
        #expect(run.state.runningProcesses.first { $0.key == Self.child }?.lastSeen == Fixture.at(0))
        let gone = run.look(10, Fixture.findings(Array(Self.family.dropFirst())))
        guard case let .exited(final) = gone.processEvents.first else {
            Issue.record("The child was not ended")
            return
        }
        #expect(final.lastSeen == Fixture.at(0))
        #expect(final.exit?.time == Fixture.at(10))
        #expect(run.violations.isEmpty)
    }

    @Test func `a list that stopped at its cap ends nothing it did not list, and the span after it is a gap`() throws {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        let capped = LookFindings(
            processes: Fixture.list([Self.family[2]], complete: false),
            signing: [:],
            sockets: [:]
        )
        let outcome = run.look(5, capped)
        #expect(outcome.processEvents.isEmpty)
        #expect(outcome.counts?.processListHitCap == true)
        let next = run.look(10, Fixture.findings(Self.family))
        #expect(next.processEvents.map(\.summary) == ["gap fellBehind"])
        #expect(try next.processEvents.first == .gap(#require(ObservationGap(
            from: Fixture.at(5),
            to: Fixture.at(10),
            reason: .fellBehind
        ))))
        #expect(run.violations.isEmpty)
    }

    @Test func `a signature read after the first look is reported at the next look as a change`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.family))
        let signed = run.look(5, Fixture.findings(Self.family, signing: [Self.tool: Fixture.signing("tool")]))
        #expect(signed.processEvents.map(\.summary) == ["changed 101"])
        guard case let .changed(record) = signed.processEvents.first else { return }
        #expect(record.signing == .known(Fixture.signing("tool")))
        #expect(run.violations.isEmpty)
    }

    @Test func `records are held to the table: another account's working folder is not covered`() {
        var run = Run()
        var daemon = Fixture.facts(Fixture.key(300), owner: Fixture.other)
        daemon.workingDirectory = .known(ObservedString("/var/example"))
        let outcome = run.look(0, Fixture.findings([daemon]))
        guard case let .appeared(record) = outcome.processEvents.first else { return }
        #expect(record.workingDirectory == .unknown(.notCovered))
        #expect(run.violations.isEmpty)
    }

    @Test func `a parent that would make a loop is not kept`() {
        var run = Run()
        // The tool names the shell as its parent while the shell cannot be identified; later the shell reads as the
        // tool's child, which cannot be.
        var readings = [ProcessReading(pid: 101, facts: .success(Fixture.facts(Self.tool, parent: Self.shell)))]
        readings.append(ProcessReading(pid: 100, facts: .failure(.refused)))
        run.look(
            0,
            LookFindings(
                processes: .success(ProcessList(processes: readings, isComplete: true)),
                signing: [:],
                sockets: [:]
            )
        )
        let loop = [Fixture.facts(Self.tool, parent: Self.shell), Fixture.facts(Self.shell, parent: Self.tool)]
        let outcome = run.look(5, Fixture.findings(loop))
        guard case let .appeared(shell) = outcome.processEvents.first else { return }
        #expect(shell.key == Self.shell)
        #expect(shell.parent == .unknown(.notReported))
        #expect(run.violations.isEmpty)
    }

    @Test func `a signature counts only for the program it was read for`() {
        // The review's S6: after an exec, the old program's signature is still passed in.
        var run = Run()
        let signature = Fixture.signing("tool")
        let first = SignatureReading(identity: signature, path: ObservedString("/opt/example/bin/example-tool"))
        let found: (String) -> LookFindings = { program in
            LookFindings(
                processes: Fixture.list([Fixture.facts(Self.tool, program: program)]),
                signing: [Self.tool: first],
                sockets: [Self.tool: .complete([])]
            )
        }
        run.look(0, found("example-tool"))
        #expect(run.state.runningProcesses.first?.signing == .known(signature))
        let execed = run.look(5, found("example-other"))
        guard case let .changed(record) = execed.processEvents.first else {
            Issue.record("The exec was not reported")
            return
        }
        #expect(record.executablePath == Fixture.path("example-other"))
        #expect(record.signing == .unknown(.notReported))
        // The new program's signature, once read, is used.
        let other = Fixture.signing("other")
        let read = LookFindings(
            processes: Fixture.list([Fixture.facts(Self.tool, program: "example-other")]),
            signing: [Self.tool: SignatureReading(
                identity: other,
                path: ObservedString("/opt/example/bin/example-other")
            )],
            sockets: [Self.tool: .complete([])]
        )
        #expect(run.look(10, read).processEvents.map(\.summary) == ["changed 101"])
        #expect(run.state.runningProcesses.first?.signing == .known(other))
        // A path that could not be read gives no signature either.
        var unread = Fixture.facts(Self.tool, program: "example-other")
        unread.executablePath = .unknown(.notReported)
        _ = run.look(15, LookFindings(processes: Fixture.list([unread]), signing: read.signing, sockets: read.sockets))
        #expect(run.state.runningProcesses.first?.signing == .unknown(.notReported))
        #expect(run.violations.isEmpty)
    }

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
}
