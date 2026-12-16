// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// Over the open-record limit a record waits, and is admitted at a later look, oldest first, with the admitting
/// look's moment.
struct SamplingLimitTests {
    static func keys(_ count: Int, from pid: Int32 = 400) -> [ProcessKey] {
        (0 ..< count).map { Fixture.key(pid + Int32($0), started: Int64(100 + $0)) }
    }

    @Test func `processes over the limit wait, and are counted as waiting at the latest look`() {
        var run = Run(limit: 2)
        let keys = Self.keys(4)
        let outcome = run.look(0, Fixture.findings(keys.map { Fixture.facts($0) }))
        #expect(outcome.processEvents.map(\.summary) == ["appeared 400", "appeared 401"])
        #expect(outcome.counts?.processesOverLimit == 2)
        #expect(run.state.processCapabilities(interval: .seconds(5)).processesOverLimit == .known(2))
        #expect(run.state.processesWaiting.map(\.key) == Array(keys.suffix(2)))
    }

    @Test func `the room an exit frees is used at the next look, oldest first, stamped with that look's moment`() {
        var run = Run(limit: 2)
        let keys = Self.keys(4)
        run.look(0, Fixture.findings(keys.map { Fixture.facts($0) }))
        // One reported process exits; a newer process appears. Nothing is admitted in the look of the exit.
        let newer = Fixture.key(500, started: 300)
        let second = run.look(5, Fixture.findings([keys[1], keys[2], keys[3], newer].map { Fixture.facts($0) }))
        #expect(second.processEvents.map(\.summary) == ["exited 400"])
        #expect(second.counts?.processesOverLimit == 3)
        // At the next look the oldest waiting process is admitted, first seen at 0, last seen at 10.
        let third = run.look(10, Fixture.findings([keys[1], keys[2], keys[3], newer].map { Fixture.facts($0) }))
        #expect(third.processEvents.map(\.summary) == ["appeared 402"])
        guard case let .appeared(admitted) = third.processEvents.first else { return }
        #expect(admitted.firstSeen == Fixture.at(0))
        #expect(admitted.lastSeen == Fixture.at(10))
        #expect(run.violations.isEmpty)
    }

    @Test func `a record that ended while it waited is never reported`() {
        var run = Run(limit: 1)
        let keys = Self.keys(2)
        run.look(0, Fixture.findings(keys.map { Fixture.facts($0) }))
        // The waiting process exits, and later the reported one: nothing about the waiting one is ever sent.
        run.look(5, Fixture.findings([Fixture.facts(keys[0])]))
        run.look(10, Fixture.findings([]))
        run.look(15, Fixture.findings([]))
        #expect(!run.processEvents.contains { $0.summary.hasSuffix("401") })
        #expect(run.state.processesWaiting.isEmpty)
        #expect(run.violations.isEmpty)
    }

    @Test func `a parent and its child seen together are admitted parent first`() {
        var run = Run(limit: 1)
        let parent = Fixture.key(600, started: 1)
        let child = Fixture.key(599, started: 2)
        run.look(0, Fixture.findings([Fixture.facts(child, parent: parent), Fixture.facts(parent)]))
        #expect(run.processEvents.map(\.summary) == ["appeared 600"])
    }

    @Test func `connections over the limit wait, and are admitted at the next look after an end`() {
        var run = Run(limit: 2)
        let agent = Fixture.key(200, started: 20)
        let three = (1 ... 3).map { Fixture.connected(
            UInt64($0),
            local: UInt16(50000 + $0),
            to: Fixture.remote(UInt8($0))
        ) }
        let first = run.look(0, Fixture.findings([Fixture.facts(agent)], sockets: [agent: .complete(three)]))
        #expect(first.connectionEvents.map(\.summary) == ["appeared 1", "appeared 2"])
        #expect(first.counts?.connectionsOverLimit == 1)
        #expect(run.state.connectionCapabilities(interval: .seconds(5)).connectionsOverLimit == .known(1))
        let second = run.look(
            5,
            Fixture.findings([Fixture.facts(agent)], sockets: [agent: .complete(Array(three.dropFirst()))])
        )
        #expect(second.connectionEvents.map(\.summary) == ["ended 1"])
        let third = run.look(
            10,
            Fixture.findings([Fixture.facts(agent)], sockets: [agent: .complete(Array(three.dropFirst()))])
        )
        #expect(third.connectionEvents.map(\.summary) == ["appeared 3"])
        guard case let .appeared(admitted) = third.connectionEvents.first else { return }
        #expect(admitted.firstSeen == Fixture.at(0))
        #expect(admitted.lastSeen == Fixture.at(10))
        #expect(run.state.connectionsWaiting.isEmpty)
        #expect(run.violations.isEmpty)
    }

    @Test func `the exited parent of a waiting process is kept, so a later look still orders it after its ancestor`() {
        var run = Run(limit: 2)
        let root = Fixture.key(9, started: 1)
        let middle = Fixture.key(7, started: 2)
        let waiting = Fixture.key(5, started: 3)
        run.look(0, Fixture.findings([
            Fixture.facts(root), Fixture.facts(middle, parent: root), Fixture.facts(waiting, parent: middle),
        ]))
        // The middle process exits; the waiting one cannot be read for two minutes, so it waits on.
        run.look(5, Fixture.findings([Fixture.facts(root), Fixture.facts(waiting)]))
        let refused = LookFindings(
            processes: .success(ProcessList(
                processes: [
                    ProcessReading(pid: 9, facts: .success(Fixture.facts(root))),
                    ProcessReading(pid: 5, facts: .failure(.refused)),
                ],
                isComplete: true
            )),
            signing: [:],
            sockets: [root: .complete([])]
        )
        // A short-lived process comes and goes meanwhile, so the table's clock moves past the middle's minute.
        var passing = refused
        if case var .success(list) = passing.processes {
            list.processes.append(ProcessReading(pid: 40, facts: .success(Fixture.facts(Fixture.key(40, started: 70)))))
            passing.processes = .success(list)
            passing.sockets[Fixture.key(40, started: 70)] = .complete([])
        }
        for moment in stride(from: 10.0, through: 130, by: 10) {
            run.look(moment, moment == 70 ? passing : refused)
        }
        #expect(run.processEvents.map(\.summary).suffix(2) == ["appeared 40", "exited 40"])
        #expect(run.state.table.latest == Fixture.at(80))
        #expect(run.state.table.process(middle) != nil)
        // Admitted, then both it and the root change in one look: the root comes first, through the exited middle.
        let admitted = run.look(135, Fixture.findings([Fixture.facts(root), Fixture.facts(waiting)]))
        #expect(admitted.processEvents.map(\.summary) == ["appeared 5"])
        let both = run.look(140, Fixture.findings([
            Fixture.facts(root, program: "example-other"), Fixture.facts(waiting, program: "example-other"),
        ]))
        #expect(both.processEvents.map(\.summary) == ["changed 9", "changed 5"])
        #expect(run.violations.isEmpty)
    }

    @Test func `a look says what the table let go of: an exit nothing needs any more, and one past its minute`() {
        // The review's S7. The waiting process names an exited parent, which the table keeps past its minute; once the
        // waiting process is gone, that look releases the parent. Later, an exit with nothing naming it is released by
        // the look whose events move the table's clock past its minute.
        var run = Run(limit: 2)
        let root = Fixture.key(9, started: 1)
        let middle = Fixture.key(7, started: 2)
        let waiting = Fixture.key(5, started: 3)
        let brief = Fixture.key(40, started: 70)
        let later = Fixture.key(41, started: 150)
        #expect(run.look(0, Fixture.findings([
            Fixture.facts(root), Fixture.facts(middle, parent: root), Fixture.facts(waiting, parent: middle),
        ])).released.isEmpty)
        #expect(run.state.processesWaiting.map(\.key) == [waiting])
        // The middle exits while the waiting process cannot be read, so it waits on and keeps the middle's record.
        let refused = { (extra: [ProcessKey]) in
            LookFindings(
                processes: .success(ProcessList(
                    processes: [
                        ProcessReading(pid: 9, facts: .success(Fixture.facts(root))),
                        ProcessReading(pid: 5, facts: .failure(.refused)),
                    ] + extra.map { ProcessReading(pid: $0.pid, facts: .success(Fixture.facts($0))) },
                    isComplete: true
                )),
                signing: [:],
                sockets: [root: .complete([])].merging(extra.map { ($0, .complete([])) }) { first, _ in first }
            )
        }
        var released: [ProcessKey] = []
        for moment in stride(from: 5.0, through: 80, by: 5) {
            released += run.look(moment, refused(moment == 70 ? [brief] : [])).released
        }
        #expect(run.processEvents.map(\.summary).suffix(2) == ["appeared 40", "exited 40"])
        #expect(run.state.table.latest == Fixture.at(75))
        #expect(released.isEmpty)
        #expect(run.state.table.process(middle)?.exit != nil)
        // The waiting process is gone: nothing names the middle any more, and its minute is long past.
        let gone = run.look(90, Fixture.findings([Fixture.facts(root)]))
        #expect(gone.released == [middle])
        #expect(run.state.table.process(middle) == nil)
        // The brief process's exit at 75 goes once a look's events move the clock past 135.
        #expect(run.look(140, Fixture.findings([Fixture.facts(root)])).released.isEmpty)
        let moved = run.look(150, Fixture.findings([Fixture.facts(root), Fixture.facts(later)]))
        #expect(moved.processEvents.map(\.summary) == ["appeared 41"])
        #expect(moved.released == [brief])
        #expect(run.violations.isEmpty)
    }

    @Test func `at the sampler's own limit, 8,189 processes are reported and the rest wait`() {
        // One below the stream's limit: one place of each buffer is kept for the latest look a resync restates.
        var run = Run()
        let keys = Self.keys(ProviderStream.openRecordLimit + 10, from: 1000)
        let outcome = run.look(0, LookFindings(
            processes: Fixture.list(keys.map { Fixture.facts($0, owner: Fixture.other) }),
            signing: [:],
            sockets: [:]
        ))
        #expect(outcome.processEvents.count == 8189)
        #expect(outcome.counts?.processesOverLimit == 11)
        #expect(run.violations.isEmpty)
    }
}
