// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The top users of a dropdown from one pass (docs/engineering/views.md §6.5): five rows, an app's four largest
/// processes and how many more, the counts of what could not be ranked or read, whose processes, and for CPU alone
/// what no listed process accounts for; the lists' age rule.
@MainActor
struct DropdownProcessListTests {
    static let now = History.base

    static func pass(
        _ groups: [[ProcessUsage]] = [],
        at time: Date = History.base,
        unattributed: Observed<Double> = .known(0.84),
        read: Int? = nil
    ) -> ProcessSnapshot {
        let made = SystemSnapshots.snapshot(groups, at: time)
        return ProcessSnapshot(
            time: made.time,
            scope: made.scope,
            coverage: ProcessCoverage(read: read ?? made.coverage.read, notReadable: 214, exited: 0),
            processes: made.processes,
            groups: made.groups,
            unattributedCPU: unattributed
        )
    }

    static func list(_ kind: DropdownKind, _ pass: ProcessSnapshot?) -> ProcessList? {
        guard case let .known(list) = DropdownProcessList.list(kind, pass: pass, cores: .known(12), at: now) else {
            return nil
        }
        return list
    }

    @Test func `five rows, an app's four largest processes, and what the list covers`() throws {
        let list = try #require(Self.list(.cpu, SystemSnapshots.calmPass(at: Self.now)))
        #expect(list.measure == .cpu)
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == ["Xcode", "Claude Code", "Cursor", "Slack", "git"])
        let xcode = try #require(list.rows.first)
        #expect(abs(xcode.figure - 1.5 / 12) < 1e-12)
        #expect(xcode.members.map { SystemDemoTests.name($0.name) } == ["Xcode 5", "Xcode 4", "Xcode 3", "Xcode 2"])
        #expect(xcode.members.first?.figure == .known(0.5 / 12))
        #expect(xcode.moreMembers == 2)
        let git = try #require(list.rows.last)
        #expect(git.id == .process(SystemSnapshots.key(47240)))
        #expect(git.members.isEmpty)
        #expect(git.moreMembers == 0)
        #expect(list.scope == .yourProcesses)
        #expect(list.notReadable == 214)
        #expect(list.unranked == 0)
        #expect(list.notInList == .unknown(.notReported))
    }

    @Test func `CPU says what no listed process accounts for, as a share of the Mac's; memory does not`() throws {
        let pass = Self.pass([[SystemSnapshots.process(1, "a", app: nil, cpu: .known(0.2))]])
        let cpu = try #require(Self.list(.cpu, pass))
        guard case let .known(share)? = cpu.notInList else {
            Issue.record("What no listed process accounts for is known when the pass knows it")
            return
        }
        #expect(abs(share - 0.84 / 12) < 1e-12)
        #expect(cpu.rows.first?.figure == 0.2 / 12)
        let memory = try #require(Self.list(.memory, pass))
        #expect(memory.measure == .memory)
        #expect(memory.notInList == nil)
        #expect(memory.rows.first?.figure == 100_000_000)
    }

    @Test func `an app whose figure is not known yet is counted, never ranked as zero`() throws {
        let pass = Self.pass([
            [SystemSnapshots.process(1, "a", app: nil, cpu: .known(0.2))],
            [SystemSnapshots.process(2, "b", app: nil, cpu: .unknown(.notReported))],
            [SystemSnapshots.process(3, "c", app: nil, cpu: .known(.nan))],
        ])
        let list = try #require(Self.list(.cpu, pass))
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == ["a"])
        #expect(list.unranked == 2)
        // An app's processes, the largest figure first.
        let app = SystemSnapshots.app("Mixed")
        let mixed = Self.pass([[
            SystemSnapshots.process(5, "first", app: app, cpu: .unknown(.notReported), memory: 50),
            SystemSnapshots.process(6, "second", app: app, cpu: .known(0.1), memory: 70),
        ]])
        let members = try #require(Self.list(.memory, mixed)?.rows.first?.members)
        #expect(members.map { SystemDemoTests.name($0.name) } == ["second", "first"])
        // Processes with the same figure, by pid, whatever the order the pass gives them in.
        let tied = Self.pass([[
            SystemSnapshots.process(9, "nine", app: app, cpu: .known(0.1), memory: 70),
            SystemSnapshots.process(5, "five", app: app, cpu: .known(0.1), memory: 70),
            SystemSnapshots.process(7, "seven", app: app, cpu: .known(0.1), memory: 70),
        ]])
        let ties = try #require(Self.list(.memory, tied)?.rows.first?.members)
        #expect(ties.map { SystemDemoTests.name($0.name) } == ["five", "seven", "nine"])
        // An app one of whose processes has no CPU figure yet has none itself: it is counted, not ranked.
        let cpuMembers = Self.list(.cpu, mixed)
        #expect(cpuMembers?.rows.isEmpty == true)
        #expect(cpuMembers?.unranked == 1)
    }

    @Test func `the lists' age rule`() {
        let pass = SystemSnapshots.calmPass(at: Self.now)
        let age = SystemProcessLists.maximumAge
        let shown = { (now: Date) in DropdownProcessList.list(.cpu, pass: pass, cores: .known(12), at: now) }
        #expect(shown(Self.now).isKnown)
        #expect(shown(Self.now.addingTimeInterval(age)).isKnown)
        #expect(shown(Self.now.addingTimeInterval(age + 0.001)) == .unknown(.notReported))
        #expect(shown(Self.now.addingTimeInterval(-0.001)) == .unknown(.notReported))
        #expect(DropdownProcessList.list(.memory, pass: nil, cores: .known(12), at: Self.now) == .unknown(.notReported))
    }

    @Test func `a pass that read nothing cannot be read, and CPU without a core count is not read yet`() {
        let empty = Self.pass(read: 0)
        let pass = SystemSnapshots.calmPass(at: Self.now)
        let list = { (pass: ProcessSnapshot, kind: DropdownKind, cores: Observed<Int>) in
            DropdownProcessList.list(kind, pass: pass, cores: cores, at: Self.now)
        }
        #expect(list(empty, .cpu, .known(12)) == .unknown(.notCovered))
        #expect(list(pass, .cpu, .unknown(.notReported)) == .unknown(.notReported))
        #expect(list(pass, .cpu, .unknown(.notCovered)) == .unknown(.notCovered))
        #expect(list(pass, .cpu, .known(0)) == .unknown(.notReported))
        #expect(list(pass, .memory, .unknown(.notReported)).isKnown)
    }
}
