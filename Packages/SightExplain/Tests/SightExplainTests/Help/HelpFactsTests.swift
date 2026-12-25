// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightExplain
import SightNet
import Testing

/// What the help pages are made from (M6-04): a Sight they don't describe, and an address that is none, are refused.
struct HelpFactsTests {
    private static func looks(
        _ connections: ProviderCapabilities = .sampling,
        _ processes: ProcessCapabilities = .sampling,
        whileAPageIsOpen: Duration = .seconds(1)
    ) -> HelpFacts.Looks? {
        HelpFacts.Looks(connections: connections, processes: processes, whileAPageIsOpen: whileAPageIsOpen)
    }

    @Test func `the sampling providers are what the pages describe`() throws {
        #expect(try #require(Self.looks()).interval == .seconds(5))
    }

    @Test func `the filter and demo mode are not`() {
        #expect(Self.looks(.contentFilter(watchOnly: true)) == nil)
        #expect(Self.looks(.contentFilter(watchOnly: false)) == nil)
        #expect(Self.looks(.demo) == nil)
        #expect(Self.looks(.sampling, .demo) == nil)
    }

    /// Each thing that the pages say of how Sight looks, changed alone.
    static let others: [(what: String, change: @Sendable (inout ProviderCapabilities) -> Void)] = [
        ("names are known", { $0.coverage.hostName = .exact }),
        ("a name has a source", { $0.nameSources = [.dnsAnswer] }),
        ("amounts are known", { $0.coverage.bytes = .exact }),
        ("no connection is missed", { $0.coverage.existence = .exact }),
        ("the times are exact", { $0.coverage.startAndEnd = .exact }),
        ("the direction is known", { $0.coverage.direction = .exact }),
        ("other accounts are seen", { $0.scope = .allProcesses }),
        ("a connection can be stopped", { $0.canEnforce = true }),
        ("a permission is needed", { $0.needsFromPerson = [.allowNetworkFilter] }),
        ("there are no looks", { $0.interval = nil }),
        ("half of the connections of a second are seen", { $0.interval = .seconds(2) }),
    ]

    @Test(arguments: others.indices)
    func `one thing that is otherwise is enough to refuse it`(index: Int) {
        var connections = ProviderCapabilities.sampling
        Self.others[index].change(&connections)
        #expect(connections != .sampling, "nothing was changed")
        #expect(Self.looks(connections) == nil, "\(Self.others[index].what)")
    }

    @Test func `programs seen as they start and end are another Sight, and so are other times`() {
        var processes = ProcessCapabilities.sampling
        processes.sameUser.startAndExit = .exact
        #expect(Self.looks(.sampling, processes) == nil)
        processes = .sampling
        processes.sameUser.existence = .exact
        #expect(Self.looks(.sampling, processes) == nil)
        #expect(Self.looks(whileAPageIsOpen: .seconds(2)) == nil)
    }

    @Test(arguments: [
        "", "localhost", "https://updates.example/list", "updates.example. Nothing else", "Updates.example",
    ])
    func `an address that is no host's name is none`(host: String) {
        #expect(HelpFacts.Updates(host: host, isReleased: true) == nil)
        #expect(UpdateText.whereACheckGoes(host: host) == nil)
    }
}
