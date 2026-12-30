// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// The provider's own gaps, the opening a new subscriber gets, and the capabilities it reports.
struct SamplingGapAndOpeningTests {
    static let shell = Fixture.key(100, started: 10)
    static let tool = Fixture.key(101, started: 11)

    static var processes: [ProcessFacts] {
        [Fixture.facts(tool, parent: shell), Fixture.facts(shell)]
    }

    static func gap(_ from: TimeInterval, _ to: TimeInterval, _ reason: GapReason) -> ObservationGap {
        ObservationGap(from: Fixture.at(from), to: Fixture.at(to), reason: reason)!
    }

    @Test func `a late look sends the gap from the last completed look to itself, on both streams`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.processes))
        let late = run.look(63, Fixture.findings(Self.processes), causes: .wokeLate)
        #expect(late.processEvents == [.gap(Self.gap(0, 63, .notRunning))])
        #expect(late.connectionEvents == [.gap(Self.gap(0, 63, .notRunning))])
        #expect(run.violations.isEmpty)
    }

    @Test func `a failed list sends nothing; the next completed look sends one gap over every failed look`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.processes))
        let failed = LookFindings(processes: .failure(.refused), signing: [:], sockets: [:])
        let first = run.look(5, failed)
        #expect(!first.isCompleted)
        #expect(first.processEvents.isEmpty && first.connectionEvents.isEmpty)
        #expect(first.counts == nil)
        run.look(10, failed, causes: .wokeLate)
        let back = run.look(15, Fixture.findings(Array(Self.processes.prefix(1))))
        #expect(back.processEvents.map(\.summary) == ["gap sourceFailed", "exited 100"])
        #expect(back.processEvents.first == .gap(Self.gap(0, 15, .sourceFailed)))
        #expect(run.state.lastCompletedLook == Fixture.at(15))
        #expect(run.violations.isEmpty)
    }

    @Test func `a look that overran or hit a cap but sent its events counts as completed`() {
        var run = Run()
        run.look(0, Fixture.findings(Self.processes))
        let capped = run.look(5, Fixture.findings(Self.processes, sockets: [Self.shell: .notRead]))
        #expect(capped.isCompleted)
        #expect(run.state.lastCompletedLook == Fixture.at(5))
        // The cap on sockets costs no gap.
        #expect(run.look(10, Fixture.findings(Self.processes)).connectionEvents.isEmpty)
        // A list of processes cut at its own costs one, from the look that was cut and not from the one before it.
        let cut = run.look(15, LookFindings(
            processes: Fixture.list(Self.processes, complete: false), signing: [:], sockets: [Self.shell: .complete([])]
        ))
        #expect(cut.isCompleted)
        let next = run.look(20, Fixture.findings(Self.processes))
        #expect(next.connectionEvents == [.gap(Self.gap(15, 20, .fellBehind))])
        #expect(next.processEvents == [.gap(Self.gap(15, 20, .fellBehind))])
        let overran = run.look(30, Fixture.findings(Self.processes), causes: .overran)
        #expect(overran.processEvents == [.gap(Self.gap(20, 30, .fellBehind))])
        #expect(run.violations.isEmpty)
    }

    @Test func `the first look sends no gap: nothing came before the stream to be missed`() {
        var run = Run()
        let failed = LookFindings(processes: .failure(.notSupported), signing: [:], sockets: [:])
        run.look(0, failed)
        let first = run.look(5, Fixture.findings(Self.processes), causes: .wokeLate)
        #expect(first.processEvents.map(\.summary) == ["appeared 100", "appeared 101"])
        #expect(run.violations.isEmpty)
    }

    @Test func `a look not after the last completed one changes nothing, and keeps what went wrong for the next`() {
        var run = Run()
        run.look(10, Fixture.findings(Self.processes))
        for moment in [4.0, 10] {
            let early = run.look(moment, Fixture.findings(Array(Self.processes.prefix(1))), causes: .wokeLate)
            #expect(!early.isCompleted)
            #expect(early.processEvents.isEmpty && early.connectionEvents.isEmpty)
        }
        #expect(run.state.runningProcesses.count == 2)
        let next = run.look(15, Fixture.findings(Self.processes))
        #expect(next.processEvents == [.gap(Self.gap(10, 15, .notRunning))])
        #expect(run.violations.isEmpty)
    }

    @Test func `before the first completed look the opening is the marker alone`() {
        let state = SamplingState(configuration: Fixture.configuration())
        #expect(state.processOpening() == [.resynchronized])
        #expect(state.connectionOpening() == [.resynchronized])
    }

    @Test func `the opening is the latest look, ancestors first, and a new subscriber's stream keeps the contract`() {
        var run = Run()
        let agent = Fixture.key(102, started: 12)
        let sockets: [ProcessKey: SocketsReading] = [Self.tool: .complete([Fixture.connected(1)])]
        run.look(0, Fixture.findings(Self.processes, sockets: sockets))
        run.look(5, Fixture.findings(Self.processes + [Fixture.facts(agent, parent: Self.tool)], sockets: sockets))

        let opening = run.state.processOpening()
        let connectionOpening = run.state.connectionOpening()
        #expect(opening.map(\.summary) == ["appeared 100", "appeared 101", "appeared 102", "resynchronized"])
        #expect(connectionOpening.map(\.summary) == ["appeared 10", "looked", "resynchronized"])
        for case let .appeared(process) in opening {
            #expect(process.lastSeen == Fixture.at(5))
        }
        guard case let .appeared(tool) = opening[1] else { return }
        #expect(tool.firstSeen == Fixture.at(0))

        // A subscriber that joins now: the opening, then what the provider sends from the next look on.
        var processAudit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
        var connectionAudit = ConnectionStreamAudit(capabilities: .sampling)
        let next = run.state.look(
            at: Fixture.at(10),
            causes: [],
            found: Fixture.findings(Array(Self.processes.prefix(1)))
        )
        for event in opening + next.processEvents {
            processAudit.check(event)
        }
        for event in connectionOpening + next.connectionEvents {
            connectionAudit.check(event)
        }
        processAudit.finish()
        connectionAudit.finish()
        #expect(processAudit.violations.isEmpty)
        #expect(connectionAudit.violations.isEmpty)
    }

    @Test func `the opening lists a parent before a child whose pid is lower`() {
        var run = Run()
        let parent = Fixture.key(900, started: 1)
        let child = Fixture.key(30, started: 2)
        let grandchild = Fixture.key(20, started: 3)
        run.look(0, Fixture.findings([
            Fixture.facts(grandchild, parent: child), Fixture.facts(child, parent: parent), Fixture.facts(parent),
        ]))
        #expect(run.state.processOpening().map(\.summary) == [
            "appeared 900", "appeared 30", "appeared 20", "resynchronized",
        ])
    }

    @Test func `a process the latest look could not read keeps its sighting, and still comes after its ancestors`() {
        // The review's S2: the child's key cannot be read at the latest look; its parent and launchd's child are read.
        var run = Run()
        let child = Fixture.key(5, started: 30)
        run.look(0, Fixture.findings([Fixture.facts(child, parent: Self.shell), Fixture.facts(Self.shell)]))
        let unread = LookFindings(
            processes: .success(ProcessList(
                processes: [
                    ProcessReading(pid: 5, facts: .failure(.refused)),
                    ProcessReading(pid: 100, facts: .success(Fixture.facts(Self.shell))),
                ],
                isComplete: true
            )),
            signing: [:],
            sockets: [Self.shell: .complete([])]
        )
        run.look(5, unread)
        let opening = run.state.processOpening()
        #expect(opening.map(\.summary) == ["appeared 100", "appeared 5", "resynchronized"])
        guard case let .appeared(aged) = opening[1] else { return }
        #expect(aged.lastSeen == Fixture.at(0))
        var audit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
        let next = run.state.look(at: Fixture.at(10), causes: [], found: unread)
        for event in opening + next.processEvents {
            audit.check(event)
        }
        #expect(audit.finish() == nil)
        #expect(audit.violations.isEmpty)
    }

    @Test func `in the opening, a connection the latest look could not read keeps its own last sighting`() throws {
        var run = Run()
        let sockets: [ProcessKey: SocketsReading] = [
            Self.shell: .complete([Fixture.connected(1, to: Fixture.remote(1))]),
            Self.tool: .complete([Fixture.connected(2, to: Fixture.remote(2))]),
        ]
        run.look(0, Fixture.findings(Self.processes, sockets: sockets))
        try run.look(
            5,
            Fixture.findings(
                Self.processes,
                sockets: [Self.tool: .failed(.refused), Self.shell: #require(sockets[Self.shell])]
            )
        )
        let opening = run.state.connectionOpening()
        #expect(opening.map(\.summary) == ["appeared 1", "appeared 2", "looked", "resynchronized"])
        guard case let .appeared(aged) = opening[1] else { return }
        #expect(aged.lastSeen == Fixture.at(0))
        var audit = ConnectionStreamAudit(capabilities: .sampling)
        for event in opening {
            audit.check(event)
        }
        #expect(audit.finish() == nil)
        #expect(audit.violations.isEmpty)
    }

    @Test func `capabilities say "not known" until the first look, then carry its counts and the interval in force`() {
        var run = Run()
        let before = run.state.connectionCapabilities(interval: .seconds(5))
        #expect(before.unreadableProcesses == .unknown(.notReported))
        #expect(before.connectionsOverLimit == .unknown(.notReported))
        #expect(run.state.processCapabilities(interval: .seconds(5)).processesOverLimit == .unknown(.notReported))
        run.look(0, Fixture.findings(Self.processes, sockets: [Self.tool: .failed(.refused)]))
        let after = run.state.connectionCapabilities(interval: .seconds(1))
        #expect(after.unreadableProcesses == .known(1))
        #expect(after.connectionsOverLimit == .known(0))
        #expect(after.interval == .seconds(1))
        #expect(after.provider == .sampling)
        #expect(after.coverage == ProviderCapabilities.sampling.coverage)
        #expect(run.state.processCapabilities(interval: .seconds(1)).interval == .seconds(1))
    }
}
