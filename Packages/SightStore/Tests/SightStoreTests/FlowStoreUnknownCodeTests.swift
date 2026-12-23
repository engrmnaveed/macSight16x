// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A code no version of Sight that is running knows, in each place of the tables that say when Sight was looking: one
/// a later version wrote, or a damaged row. The rest is read, nothing more is said to have been observed than was, and
/// the row is counted (store.md §15.7).
struct FlowStoreUnknownCodeTests {
    private static let hour = Made.time(0) ..< Made.time(3600)

    /// What a read gives of the store `made()` makes.
    struct Seen: Hashable {
        var runs = 2
        var gaps: Set<FlowGapRecord>
        var minutes = 3
        var unreadable = 0
        var unrecognized = 0
    }

    /// One code changed, and what is then read.
    struct Case: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let expected: Seen

        init(_ sql: String, _ change: (inout Seen) throws -> Void) rethrows {
            testDescription = sql
            var seen = Seen(gaps: FlowStoreUnknownCodeTests.gaps)
            try change(&seen)
            expected = seen
        }
    }

    private static func gap(
        _ source: ConnectionProviderID = .sampling,
        _ stream: FlowStream = .connections,
        _ reason: Observed<GapReason> = .known(.fellBehind)
    ) -> FlowGapRecord {
        try! FlowGapRecord(source: source, stream: stream, from: Made.time(5), to: Made.time(9), reason: reason)
    }

    /// Another gap, which no case changes.
    private static let other = try! FlowGapRecord(
        source: .contentFilter,
        stream: .processes,
        from: Made.time(70),
        to: Made.time(80),
        reason: .known(.switchedOff)
    )

    static let gaps: Set = [gap(), other]

    /// A store with both providers' runs, three minutes of coverage of the one that looks, and two gaps.
    private func made() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.observe(minutes: 0 ..< 3)
        let first = try #require(ObservationGap(from: Made.time(5), to: Made.time(9), reason: .fellBehind))
        let second = try #require(ObservationGap(from: Made.time(70), to: Made.time(80), reason: .switchedOff))
        try await fixture.store.write(FlowBatch(gaps: [
            FlowGap(source: .sampling, stream: .connections, gap: first),
            FlowGap(source: .contentFilter, stream: .processes, gap: second),
        ]))
        return fixture
    }

    private func seen(in fixture: FlowStoreFixture) async throws -> Seen {
        let observation = try await fixture.store.observation(over: Self.hour)
        #expect(Set(observation.gaps).count == observation.gaps.count)
        return Seen(
            runs: observation.runs.count,
            gaps: Set(observation.gaps),
            minutes: observation.coverage.count,
            unreadable: observation.unreadable,
            unrecognized: observation.unrecognized
        )
    }

    // MARK: - Each code

    /// A gap is never lost: leaving it out would say that Sight was looking. 5 to 15 are the reasons the table leaves
    /// room for.
    static let ofGaps: [Case] = [5, 12, 15, 99, -1].map { code in
        Case("UPDATE flow_gap SET reason = \(code) WHERE source = 0") { seen in
            seen.gaps = [gap(.sampling, .connections, .unknown(.notReported)), other]
            seen.unrecognized = 1
        }
    } + [2, 7].map { code in
        // 2 is demo mode's, which the store never writes.
        Case("UPDATE flow_gap SET source = \(code) WHERE source = 0") { seen in
            seen.gaps = [gap(.sampling), gap(.contentFilter), other]
            seen.unrecognized = 1
        }
    } + [
        Case("UPDATE flow_gap SET stream = 2 WHERE source = 0") { seen in
            seen.gaps = [gap(.sampling, .connections), gap(.sampling, .processes), other]
            seen.unrecognized = 1
        },
        Case("UPDATE flow_gap SET source = 7, stream = 2, reason = 5 WHERE source = 0") { seen in
            let sources: [ConnectionProviderID] = [.sampling, .contentFilter]
            seen.gaps = Set(sources.flatMap { source in
                FlowStream.allCases.map { gap(source, $0, .unknown(.notReported)) }
            } + [other])
            seen.unrecognized = 1
        },
    ]

    /// A run says that Sight was looking, so one that cannot be read is left out with its minutes, and they were not
    /// observed. A later source of names takes nothing from that.
    static let ofRuns: [Case] = [
        "source = 2", "source = 7", "scope = 2", "cov_existence = 4", "cov_process = 4", "cov_remote = 4",
        "cov_host = 4", "cov_bytes = 4", "cov_start_end = 4", "cov_direction = 4", "offset_settled = 2",
        "can_enforce = 2",
    ].map { change in
        Case("UPDATE flow_run SET \(change) WHERE source = 0") { seen in
            seen.runs = 1
            seen.minutes = 0
            seen.unreadable = 1
        }
    } + [8, 128, 256].map { mask in
        Case("UPDATE flow_run SET name_sources = \(mask) WHERE source = 0") { $0.unrecognized = 1 }
    }

    /// A minute says what a provider was doing, and one with no reading was not observed.
    static let ofMinutes: [Case] = [
        "state = 3", "state = 7", "state = 8", "unreadable = NULL, unreadable_unknown = 4",
        "over_limit = NULL, over_limit_unknown = 4", "processes_over_limit = NULL, processes_over_limit_unknown = 4",
    ].map { change in
        Case("UPDATE flow_coverage SET \(change) WHERE minute = \(Made.minute + 60)") { seen in
            seen.minutes = 2
            seen.unreadable = 1
        }
    }

    @Test(arguments: ofGaps + ofRuns + ofMinutes)
    func `the rest is read, and the row with the code claims nothing`(_ change: Case) async throws {
        let fixture = try await made()
        try await fixture.damage(change.testDescription)
        #expect(try await seen(in: fixture) == change.expected)
    }

    @Test func `a store whose every code is known reads as it was written`() async throws {
        let fixture = try await made()
        #expect(try await seen(in: fixture) == Seen(gaps: Self.gaps))
        #expect(try await fixture.store.unfinishedRuns().map(\.run) == [
            FlowStoreFixture.looksRun, FlowStoreFixture.exactRun,
        ])
    }

    // MARK: - A run with a later source of names

    @Test func `a run with a later source of names is read with those that are known`() async throws {
        let fixture = try await made()
        try await fixture.write(MadeFlow.exact().opened(fixture.exact))
        // DNS answers, and one this version does not know.
        try await fixture.damage("UPDATE flow_run SET name_sources = 10 WHERE id = \(fixture.exact.rawValue)")
        let latest = try #require(try await fixture.store.latestRun(of: .contentFilter))
        #expect(latest.id == fixture.exact)
        #expect(latest.run.nameSources == [.dnsAnswer])
        #expect(latest.run.coverage == FlowStoreFixture.exactRun.coverage)
        #expect(try await fixture.store.unfinishedRuns().map(\.id) == [fixture.looks, fixture.exact])
        #expect(try await fixture.store.openConnections().runs[fixture.exact] == latest)
    }

    @Test func `nothing is written for a run with a code that is not known, as before`() async throws {
        let fixture = try await made()
        try await fixture.write(MadeFlow.exact().opened(fixture.exact))
        #expect(try await fixture.refusal(of: MadeFlow.exact().updated()) == nil)
        try await fixture.damage("UPDATE flow_run SET name_sources = 15 WHERE id = \(fixture.exact.rawValue)")
        #expect(try await fixture.refusal(of: MadeFlow.exact().updated()) == "unknownRun")
    }
}
