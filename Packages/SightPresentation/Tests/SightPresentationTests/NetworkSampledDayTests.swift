// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The page of a day that only the sampling provider saw (views.md §15.2, §15.5), through the feed's own keeper: what
/// it counts, what it says it cannot see, and whose processes it covers.
@Suite(.hangCeiling)
@MainActor
struct NetworkSampledDayTests {
    /// The page of the sample day as one observer saw it, at a moment.
    static func page(seenBy observer: DemoObserver, at moment: Date = NetworkDay.now) async throws -> NetworkPage {
        let activity = try ActivityDemoTests.activity(seenBy: observer)
        let network = DemoDayTelling(scenario: ActivityDemoTests.scenario, activity: activity)
        let keeper = LedgerKeeper(source: network.source, context: ActivityDemoTests.context)
        return try #require(await keeper.read(at: moment)).page
    }

    @Test func `the sampled day counts addresses, and says what it cannot see and whose it covers`() async throws {
        let list = try await NetworkDay.list(Self.page(seenBy: .sampler))
        let headline = try #require(list.headline)
        #expect(headline.hasPrefix("Sight saw this Mac connected to "))
        #expect(headline.hasSuffix(" different addresses today."))
        #expect(list.notes == [
            "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted.",
            "Sight looks every 5 seconds, so short connections can be missed.",
            "Sight can't see lookups on this Mac, so it has no names for these addresses.",
            SystemText.networkNoUsers,
            "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't "
                + "counted.",
        ])
        #expect(list.stopped == nil && list.covers == .yourProcesses)
    }

    /// The complete product sees every process, so the page has nothing to say of whose it covers.
    @Test func `the guide's day says nothing of whose processes it covers`() async throws {
        #expect(try await NetworkDay.list(Self.page(seenBy: .everything)).covers == nil)
    }

    /// How a source finds connections says nothing of whose it finds: that is its own to say, on a day with places in
    /// it and on an empty one.
    @Test(arguments: [Coverage.exact, .sampled], [false, true])
    func `whose processes a day covers is what its source says, however it looks`(
        coverage: Coverage, isOwnProcessesOnly: Bool
    ) async throws {
        let covers: ProcessList.Scope? = isOwnProcessesOnly ? .yourProcesses : nil
        let connection = try NetworkDay.connection(after: 60)
        for inputs in [[connection], []] {
            let given = LedgerInputs(
                book: NetworkDay.book(), mark: 1, inputs: inputs, coverage: coverage,
                isOwnProcessesOnly: isOwnProcessesOnly
            )
            let page = try await LedgerKeeperTests.read(NetworkDay.keeper { given.read(through: $1) }).page
            #expect(try (inputs.isEmpty ? NetworkDay.empty(page).covers : NetworkDay.list(page).covers) == covers)
        }
    }

    /// As the day begins nothing has been found yet.
    @Test func `an empty sampled day says whose processes it covers too`() async throws {
        let empty = try await NetworkDay.empty(Self.page(seenBy: .sampler, at: NetworkDay.at(0, 0)))
        #expect(empty == NetworkEmpty(
            title: "Sight has seen nothing go online today.",
            notes: ["Sight looks every 5 seconds, so short connections can be missed."],
            covers: .yourProcesses
        ))
    }
}
