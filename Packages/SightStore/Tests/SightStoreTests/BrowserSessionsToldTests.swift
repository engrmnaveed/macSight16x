// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Activity goes by what its day's source says of the sessions it treats as a browser's (views.md §16.5), so a real
/// store's day has to say it in every telling, the first of each book among them, by the identifiers that its
/// connections have. The page may be told of nothing else that says it.
@Suite(.timeLimit(.minutes(25)))
struct BrowserSessionsToldTests {
    /// Agents' sessions whose own program is a browser by the list, by its signature or by the app it is in.
    private static let known: Set<MadeRoot> = [.signed, .added, .addedSigned]

    private static let day = FlowStoreFixture.day

    /// A day, the next one, and that one after an erase: when the sessions connect, and when the day is read.
    private enum Stage: Int, CaseIterable {
        case day, nextDay, erased

        var connects: Double {
            [60, BrowserSessionsToldTests.day + 60, BrowserSessionsToldTests.day + 1860][rawValue]
        }

        var reads: Double {
            connects + 300
        }

        func flow(of root: MadeRoot) throws -> MadeFlow {
            let number = UInt8(100 * rawValue / 2 + root.rawValue + 1)
            return try MadeFlow.seen(
                number, at: connects + Double(root.rawValue), to: number, root.tool(5000 + Int32(root.rawValue))
            ).ended(at: connects + 120)
        }
    }

    @Test func `every telling names the sessions that are a browser's, from the first of a book`() async throws {
        let fixture = try await FlowStoreFixture.make()
        // Activity's own, which goes on from day to day, and one that is opened at each stage.
        let goesOn = Self.days(fixture, PipelineProgram.browsers)
        var position: LedgerPosition?
        for stage in Stage.allCases {
            try await Self.write(stage, in: fixture)
            let raw = try await Self.told(Self.days(fixture, BrowserList(bundlePaths: [], signatures: [])), at: stage)
            let bursts = BurstGrouper.group(raw.flatMap(\.inputs.inputs))
            #expect(bursts.count == MadeRoot.allCases.count)
            #expect(raw.flatMap(\.sessions.browsers).isEmpty, "the list is empty")

            let further = try await Self.told(goesOn, from: position, at: stage)
            position = further.last?.inputs.position
            for tellings in try await [further, Self.told(Self.days(fixture, PipelineProgram.browsers), at: stage)] {
                let browsers = try Self.sessions(of: Self.known, in: tellings, at: stage)
                #expect(tellings.count > 1 && tellings.first?.inputs.follows == nil)
                #expect(tellings.allSatisfy { $0.sessions.browsers == browsers })
                // As the page counts it, by the first telling alone, over connections that have their places still.
                var counted = TimelineBrowsers()
                #expect(counted.withoutPlaces(bursts).allSatisfy { $0.destination != .ofBrowsersSession })
                try counted.count(of: #require(tellings.first).sessions)
                let hidden = counted.withoutPlaces(bursts).filter { $0.destination == .ofBrowsersSession }
                #expect(Set(hidden.compactMap(\.subject.session)) == browsers && hidden.count == Self.known.count)
            }
        }
    }

    /// Stores a stage's connections, one of each session, and that every run was read until the stage is asked for: a
    /// day is told no further than the run that is furthest behind.
    private static func write(_ stage: Stage, in fixture: FlowStoreFixture) async throws {
        guard stage == .erased else {
            for root in MadeRoot.allCases {
                try await fixture.write(stage.flow(of: root).opened(fixture.looks))
            }
            return try await fixture.look(at: stage.reads)
        }
        let erased = Made.time(stage.connects - 60)
        #expect(try await fixture.store.eraseActivity(at: erased) == .done)
        let run = try FlowRun(capabilities: .sampling, started: erased, streamOffset: 0, offsetSettled: true)
        let id = try await fixture.store.openRun(run)
        for root in MadeRoot.allCases {
            try await fixture.write(stage.flow(of: root).opened(id))
        }
        let read = Made.time(stage.reads)
        try await fixture.store.write(FlowBatch(runs: [
            FlowRunProgress(run: id, of: run, readThrough: read, latestLook: read, ended: nil),
        ]))
    }

    private static func days(_ fixture: FlowStoreFixture, _ browsers: BrowserList) -> StoredDays {
        // In parts, so that a first telling has not all of the day.
        StoredDays(
            store: fixture.store, sources: [.sampling], names: DayNames(agents: [], browsers: browsers), partSize: 4
        ) { $0 < Made.time(day) ? Made.time(0) : Made.time(day) }
    }

    /// Every telling of the day of a stage, from where a page is.
    private static func told(
        _ days: StoredDays, from start: LedgerPosition? = nil, at stage: Stage
    ) async throws -> [DayTelling] {
        var (tellings, position): ([DayTelling], LedgerPosition?) = ([], start)
        repeat {
            let told = try await days.tell(from: position, at: Made.time(stage.reads))
            tellings.append(told)
            position = told.inputs.position
            // A part that moves nothing on would be asked for for ever.
            try #require(tellings.count < 50)
        } while tellings.last?.inputs.hasMore == true
        return tellings
    }

    /// The identifiers that the connections of some roots have for their sessions.
    private static func sessions(
        of roots: Set<MadeRoot>, in tellings: [DayTelling], at stage: Stage
    ) throws -> Set<SessionID> {
        let connections = try Set(roots.map { try stage.flow(of: $0).id })
        let sessions = Set(tellings.flatMap(\.inputs.inputs).compactMap { input -> SessionID? in
            guard case let .connection(record) = input, connections.contains(record.id) else { return nil }
            return record.subject.session
        })
        #expect(sessions.count == roots.count)
        return sessions
    }
}
