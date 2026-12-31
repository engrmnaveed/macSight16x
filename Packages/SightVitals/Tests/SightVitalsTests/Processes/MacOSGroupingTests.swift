// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

struct MacOSGroupingTests {
    typealias Fixture = ProcessFixtures
    private let service = "/usr/libexec/example"
    private let framework = "/System/Library/Frameworks/Example.framework/XPCServices/worker"

    @Test func `a mixed pass keeps apps and tools separate and counts every process once`() throws {
        let finder = "/System/Library/CoreServices/Finder.app"
        let dock = "/System/Library/CoreServices/Dock.app"
        let current = Fixture.pass([
            Fixture.counters(16), Fixture.counters(13, path: framework),
            Fixture.counters(15, path: "/bin/zsh"), Fixture.counters(10, path: service),
            Fixture.counters(17, path: dock + "/Contents/MacOS/Dock"),
            Fixture.counters(14, path: finder + "/Contents/Helper.app/Contents/MacOS/tool"),
            Fixture.counters(11, path: "/usr/local/bin/macOS"),
            Fixture.counters(12, path: finder + "/Contents/MacOS/Finder"),
        ], notReadable: 3)
        let first = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        #expect(first.groups.map(\.id) == [
            .macOS, .process(Fixture.key(11)), .app(ObservedString(finder)), .process(Fixture.key(15)),
            .process(Fixture.key(16)), .app(ObservedString(dock)),
        ])
        #expect(first.groups.map { $0.processes.map(\.pid) } == [[10, 13], [11], [12, 14], [15], [16], [17]])
        #expect(first.groups.first?.app == nil)
        #expect(first.coverage == ProcessCoverage(read: 8, notReadable: 3, exited: 0))
        #expect(first.topGroups(5, by: .cpu).unranked == 6)
        let saved = try JSONEncoder().encode(first)
        #expect(try JSONDecoder().decode(ProcessSnapshot.self, from: saved) == first)
    }

    @Test func `tools directly in both sbin folders keep their own rows`() {
        let paths = ["/usr/sbin/tool", "/sbin/tool"]
        for path in paths {
            #expect(ProcessLocation(ObservedString(path)) == .other)
        }
        let current = Fixture.pass([
            Fixture.counters(10, path: service),
            Fixture.counters(11, path: paths[0]),
            Fixture.counters(12, path: paths[1]),
        ])
        let pass = Fixture.snapshot(previous: nil, current: current, context: Fixture.first)
        #expect(pass.groups.map(\.id) == [.macOS, .process(Fixture.key(11)), .process(Fixture.key(12))])
        #expect(pass.groups.map { $0.processes.map(\.pid) } == [[10], [11], [12]])
    }

    @Test func `service totals rank by their first member on ties`() throws {
        let before = Fixture.pass([Fixture.counters(11), Fixture.counters(10, path: service)])
        let after = Fixture.pass([
            Fixture.counters(11, cpuSeconds: 3),
            Fixture.counters(13, path: framework, cpuSeconds: 1, footprint: 2, written: 4, joules: 2, startedAt: 0.5),
            Fixture.counters(10, path: service, cpuSeconds: 2, footprint: 3, read: 5, joules: 1),
        ])
        let pass = Fixture.snapshot(previous: before, current: after, context: Fixture.after(1))
        let group = try #require(pass.topGroups(1, by: .cpu).entries.first)
        #expect(group.id == .macOS)
        #expect(group.cpu == .known(3))
        #expect(group.memory == .known(5))
        #expect(group.value(of: .disk) == .known(9))
        #expect(group.energy == .known(3))
        let remaining = Fixture.pass([Fixture.counters(10, path: service, cpuSeconds: 3)])
        let loss = Fixture.snapshot(previous: after, current: remaining, context: Fixture.after(1))
        #expect(loss.groups.first?.processes == [Fixture.key(10)])
        #expect(loss.groups.first?.cpu == .unknown(.notReported))
    }

    @Test func `crossing the macOS boundary costs both rows one interval`() {
        for entering in [true, false] {
            let before = Fixture.pass([
                Fixture.counters(10, path: service), Fixture.counters(12, path: Fixture.Paths.app),
                Fixture.counters(11, path: entering ? Fixture.Paths.helper : framework),
            ], ticks: Fixture.ticks(cores: 4, busy: 0, idle: 0))
            let after = Fixture.pass([
                Fixture.counters(11, path: entering ? framework : Fixture.Paths.helper, cpuSeconds: 0.5, footprint: 2),
                Fixture.counters(10, path: service, cpuSeconds: 0.25, footprint: 3),
                Fixture.counters(12, path: Fixture.Paths.app),
            ], ticks: Fixture.ticks(cores: 4, busy: 50, idle: 50))
            let pass = Fixture.snapshot(previous: before, current: after, context: Fixture.after(1))
            #expect(pass.process(Fixture.key(11))?.cpu == .known(0.5))
            #expect(pass.unattributedCPU == .known(1.25))
            #expect(pass.groups.map(\.memory) == (entering ? [.known(5), .known(0)] : [.known(3), .known(2)]))
            for measure in [ProcessMeasure.cpu, .disk, .energy] {
                #expect(pass.topGroups(5, by: measure).unranked == 2)
            }
            let next = Fixture.snapshot(previous: after, current: after, context: Fixture.after(1))
            #expect(next.topGroups(5, by: .cpu).unranked == 0)
        }
    }

    @Test func `a missing and recovered path leaves no empty group`() {
        let lone = Fixture.pass([Fixture.counters(10)])
        let known = Fixture.pass([Fixture.counters(10, path: service)])
        let missing = Fixture.snapshot(previous: known, current: lone, context: Fixture.after(1))
        #expect(missing.groups.map(\.id) == [.process(Fixture.key(10))])
        #expect(missing.topGroups(5, by: .cpu).unranked == 1)
        let recovered = Fixture.snapshot(previous: lone, current: known, context: Fixture.after(1))
        #expect(recovered.groups.map(\.id) == [.macOS])
        #expect(recovered.topGroups(5, by: .cpu).unranked == 1)
    }
}
