// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// "Covers" and "Your processes" on the Activity page (views.md §13.8): said once, at 1×, where the source sees the
/// person's own processes and no others.
@Suite(.hangCeiling)
@MainActor
struct ActivityCoversTests {
    typealias Sampled = ActivitySampledDayTests

    /// Whose processes the timeline of a source says it covers.
    static func covers(_ source: DaySource, depth: Depth = .glance) async throws -> ProcessList.Scope? {
        try await Sampled.read(Sampled.feed(source), depth: depth).covers
    }

    /// The two pages of one day, told by the one source that both have, say one thing of it.
    @Test(arguments: [(DemoObserver.everything, nil), (.sampler, ProcessList.Scope.yourProcesses)])
    func `whose processes a day covers is said as Network says it of the same day`(
        observer: DemoObserver, covers: ProcessList.Scope?
    ) async throws {
        let activity = try ActivityDemoTests.activity(seenBy: observer)
        let source = DemoDayTelling(scenario: ActivityDemoTests.scenario, activity: activity).source
        #expect(try await Self.covers(source) == covers)
        #expect(try await Self.covers(source, depth: .detail) == nil)
        #expect(try await NetworkDay.list(NetworkSampledDayTests.page(seenBy: observer)).covers == covers)
    }

    /// How a source finds connections says nothing of whose it finds, and nor does what it found.
    @Test func `whose processes a day covers is what its source says, on an empty day too`() async throws {
        let seen = try ActivityCompleteTests.seen()
        let looked = try ActivityCompleteTests.looked(until: nil)
        for changes in [[], [looked], [seen]] {
            for scope in [ProcessScope.allProcesses, .sameUser] {
                var provider = ProviderCapabilities.sampling
                provider.scope = scope
                let source = DaySource.changes(coverage: DayCoverage([provider])) { moment in
                    changes + [.watermark(DemoActivity.watermark(at: moment))]
                }
                #expect(try await Self.covers(source) == (scope == .sameUser ? .yourProcesses : nil))
            }
        }
    }
}
