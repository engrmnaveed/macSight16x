// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's lists from one per-process pass (B16): each panel's top three, the table's top five by CPU with their
/// processes, CPU as a share of the Mac's, and what each list covers. An unknown figure is never zero.
@Suite(.hangCeiling)
struct SystemProcessListsTests {
    typealias Snap = SystemSnapshots

    static let lists = SystemProcessLists(snapshot: Snap.calm, cores: .known(12))

    @MainActor
    @Test func `a single service opens and counts once when unranked`() throws {
        let pass = Snap.grouped([
            Snap.process(10, "one", app: nil, cpu: .unknown(.notReported), path: "/usr/libexec/one"),
            Snap.process(11, "two", app: nil, cpu: .known(0.01)),
        ])
        let lists = SystemProcessLists(snapshot: pass, cores: .known(12))
        #expect(Self.names(lists.cpu) == ["two", "macOS"])
        guard case let .known(table) = lists.table else {
            Issue.record("Missing table")
            return
        }
        let row = try #require(table.rows.last)
        #expect(row.id == .macOS)
        #expect(row.processCount == 1 && row.canOpen)
        #expect(row.members.map(\.id) == [Snap.key(10)])
        let cpu = try #require(DropdownProcessListTests.list(.cpu, pass))
        #expect(cpu.unranked == 1)
        #expect(cpu.rows.map(\.id) == [.process(Snap.key(11))])
        #expect(cpu.notInList == .known(0.0625))
        let disk = try #require(DropdownProcessListTests.list(.disk, pass))
        let service = try #require(disk.rows.first { $0.id == .macOS })
        #expect(service.members.map(\.id) == [Snap.key(10)])
        #expect(service.canOpen)
    }

    /// A name as the test reads it: the text, or "?" when it is not known.
    static func text(_ name: Observed<ObservedString>) -> String {
        guard case let .known(name) = name else { return "?" }
        return name.untrusted
    }

    static func names(_ list: Observed<SystemUserList>) -> [String] {
        guard case let .known(list) = list else { return [] }
        return list.rows.map { Self.text($0.name) }
    }

    static func figures(_ list: Observed<SystemUserList>) -> [Observed<Double>] {
        guard case let .known(list) = list else { return [] }
        return list.rows.map(\.figure)
    }

    @Test func `the CPU list is the top three apps, as a share of the whole Mac`() {
        #expect(Self.names(Self.lists.cpu) == ["Xcode", "Claude Code", "Cursor"])
        // Xcode's six processes use 0 + 0.1 + … + 0.5 = 1.5 cores of 12; Claude Code's two 1.08.
        let shares = Self.figures(Self.lists.cpu).map { figure -> Double in
            guard case let .known(value) = figure else { return -1 }
            return (value * 1000).rounded() / 1000
        }
        #expect(shares == [0.125, 0.09, 0.04])
    }

    @Test func `the memory, disk and power lists rank by their own measure`() {
        #expect(Self.names(Self.lists.memory) == ["Cursor", "Claude Code", "Xcode"])
        #expect(Self.names(Self.lists.disk) == ["Safari", "Xcode", "Claude Code"])
        #expect(Self.names(Self.lists.power) == ["Xcode", "Claude Code", "Cursor"])
        guard case let .known(power) = Self.lists.power else {
            Issue.record("The power list is known")
            return
        }
        #expect(power.measure == .power)
        // Watts as measured, not divided by the cores.
        #expect(power.rows.first?.figure == .known(3.0))
    }

    @Test func `the table is the top five by CPU, with the rest counted and what it covers`() throws {
        guard case let .known(table) = Self.lists.table else {
            Issue.record("The table is known")
            return
        }
        #expect(table.rows.map { Self.text($0.name) } == ["Xcode", "Claude Code", "Cursor", "Slack", "git"])
        #expect(table.moreApps == 1)
        #expect(table.scope == .yourProcesses)
        #expect(table.notReadable == 214)
        let xcode = try #require(table.rows.first)
        #expect(xcode.processCount == 6)
        #expect(xcode.members.map(\.id.pid) == [705, 704, 703, 702])
        #expect(xcode.moreMembers == 2)
        let claude = try #require(table.rows.dropFirst().first)
        #expect(claude.memory == .known(1_130_000_000))
        #expect(claude.power == .known(1.6 + 0.8))
    }

    /// A process outside any app is a row of its own, named by its process, with no members to open.
    @Test func `a lone process is its own row, with no processes under it`() throws {
        guard case let .known(table) = Self.lists.table else {
            Issue.record("The table is known")
            return
        }
        let git = try #require(table.rows.first { row in Self.text(row.name) == "git" })
        #expect(git.id == ProcessList.RowID.process(Snap.key(47240)))
        #expect(git.processCount == 1)
        #expect(git.members.isEmpty)
        #expect(!git.canOpen)
    }

    @Test func `with the core count not known, CPU is not known, and the other lists are unchanged`() {
        let lists = SystemProcessLists(snapshot: Snap.calm, cores: .unknown(.notReported))
        #expect(Self.figures(lists.cpu).allSatisfy { $0 == .unknown(.notReported) })
        #expect(lists.memory == Self.lists.memory)
        let zero = SystemProcessLists(snapshot: Snap.calm, cores: .known(0))
        #expect(Self.figures(zero.cpu).allSatisfy { $0 == .unknown(.notReported) })
    }

    /// On a process's first pass its rate is unknown: the app is still listed, after those with a figure, and never
    /// as zero.
    @Test func `apps with no figure yet follow those with one, never as zero`() {
        let snapshot = Snap.snapshot([
            [Snap.process(10, "Mail", app: Snap.app("Mail"), cpu: .unknown(.notReported))],
            [Snap.process(20, "Notes", app: Snap.app("Notes"), cpu: .known(0.2))],
        ])
        let lists = SystemProcessLists(snapshot: snapshot, cores: .known(4))
        #expect(Self.names(lists.cpu) == ["Notes", "Mail"])
        #expect(Self.figures(lists.cpu) == [.known(0.05), .unknown(.notReported)])
        guard case let .known(table) = lists.table else {
            Issue.record("The table is known")
            return
        }
        #expect(table.rows.map(\.cpu) == [.known(0.05), .unknown(.notReported)])
        #expect(table.moreApps == 0)
    }

    @Test func `a pass that could read no process covers nothing`() {
        let lists = SystemProcessLists(snapshot: Snap.snapshot([], notReadable: 600), cores: .known(12))
        #expect(lists.cpu == .unknown(.notCovered))
        #expect(lists.table == .unknown(.notCovered))
    }

    /// The lists say "right now": from a pass more than three of the per-process sampler's intervals old, or dated
    /// after now, every list reads as not reported, as a stopped source's value does.
    @Test func `lists stand for now for three of the sampler's intervals, and never before their pass`() {
        let start = Snap.calm.time
        #expect(SystemProcessLists.maximumAge == 6)
        #expect(Self.lists.time == start)
        for age in [0.0, 2, 6] {
            #expect(Self.lists.shown(at: start.addingTimeInterval(age)) == Self.lists, "\(age)")
        }
        for age in [6.001, 30, -0.5] {
            #expect(Self.lists.shown(at: start.addingTimeInterval(age)) == .notReadYet, "\(age)")
        }
        let uncovered = SystemProcessLists(snapshot: Snap.snapshot([], notReadable: 600), cores: .known(12))
        #expect(uncovered.shown(at: start.addingTimeInterval(7)) == .notReadYet)
        #expect(SystemProcessLists.notReadYet.shown(at: start) == .notReadYet)
    }

    @Test func `before the first pass every list is not read yet`() {
        let lists = SystemProcessLists.notReadYet
        #expect([lists.cpu, lists.memory, lists.disk, lists.power].allSatisfy { $0 == .unknown(.notReported) })
        #expect(lists.table == .unknown(.notReported))
    }

    @Test func `the order does not depend on the order the pass listed the apps in`() {
        let reversed = ProcessSnapshot(
            time: Snap.calm.time,
            scope: Snap.calm.scope,
            coverage: Snap.calm.coverage,
            processes: Snap.calm.processes,
            groups: Snap.calm.groups.reversed(),
            unattributedCPU: Snap.calm.unattributedCPU
        )
        #expect(SystemProcessLists(snapshot: reversed, cores: .known(12)) == Self.lists)
    }
}
