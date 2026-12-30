// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

extension AgentsNotice {
    /// So many agents, as the guide's formatter has them.
    static func count(_ number: Int) throws -> Count {
        try #require(Count(number, formatter: AgentsWords.context.formatter))
    }

    /// One of each, in the order they claim least first, those that speak of agents of so many.
    static func each(of number: Int = 2) throws -> [AgentsNotice] {
        let count = try count(number)
        return [
            .notVisibleYet, .registryRefused, .cannotTell, .stillLooking, .notListedYet(count), .notListed(count),
            .inAnotherAccount(count), .empty, .possibleAgentsNeedNetworkVisibility,
        ]
    }
}

/// Where the Agents list's notices stand, and which are shown when several apply (the lead's rulings F3 on the review,
/// K2 on the check and P1 on the list's view). The order is held here, not by each page maker.
struct AgentsNoticeTests {
    typealias Shown = AgentsNotice.Shown

    static let network = AgentsNotice.possibleAgentsNeedNetworkVisibility

    /// Ruling F3: a notice says where it stands. In place of the rows only when there is nothing to list; when
    /// recognized agents are listed, the possible agents' notice is a line under the list. Ruling P1: that notice never
    /// stands in place of the rows, since agents can be found without network visibility.
    @Test func `a notice stands in place of the rows only when there is nothing to list`() throws {
        #expect(Self.network.placement(listsRows: true) == .underTheRows)
        #expect(Self.network.placement(listsRows: false) == .underTheRows)
        // "No agents found." and "Agents aren't visible yet." are for a page with nothing to list, and only then.
        let only: [AgentsNotice] = [.empty, .notVisibleYet]
        for notice in try AgentsNotice.each() where notice != Self.network {
            #expect(notice.placement(listsRows: false) == .inPlaceOfRows)
            #expect(notice.placement(listsRows: true) == (only.contains(notice) ? nil : .underTheRows))
        }
    }

    /// Ruling K2: with nothing to list, the notice that claims least stands in place of the rows, so "Agents aren't
    /// visible yet." is never joined by the network notice, which would imply that recognized agents would then
    /// appear; with rows listed, the notices that may stand under them do, in the same order.
    @Test func `the notices shown, and where, when several apply`() throws {
        #expect(AgentsNotice.shown([.notVisibleYet, Self.network], listsRows: false)
            == [Shown(notice: .notVisibleYet, placement: .inPlaceOfRows)])
        #expect(AgentsNotice.shown([.registryRefused, Self.network, .empty], listsRows: false)
            == [Shown(notice: .registryRefused, placement: .inPlaceOfRows)])
        let count = try AgentsNotice.count(1)
        #expect(AgentsNotice.shown([.inAnotherAccount(count), .stillLooking], listsRows: false)
            == [Shown(notice: .stillLooking, placement: .inPlaceOfRows)])
        #expect(AgentsNotice.shown([.inAnotherAccount(count), .stillLooking], listsRows: true) == [
            Shown(notice: .stillLooking, placement: .underTheRows),
            Shown(notice: .inAnotherAccount(count), placement: .underTheRows),
        ])
        #expect(AgentsNotice.shown([], listsRows: false).isEmpty)
        #expect(AgentsNotice.shown([.empty, .notVisibleYet], listsRows: true).isEmpty)
    }

    /// Ruling P1, the later one: with no agent running and only possible agents not findable, agents can be found and
    /// none was. The page says so, with the network notice under it. That none was found is a claim, so the network
    /// notice alone does not bring it.
    @Test func `the network notice stands under No agents found, and does not bring it`() {
        let under = Shown(notice: Self.network, placement: .underTheRows)
        #expect(AgentsNotice.shown([.empty, Self.network], listsRows: false)
            == [Shown(notice: .empty, placement: .inPlaceOfRows), under])
        #expect(AgentsNotice.shown([Self.network], listsRows: false) == [under])
    }

    /// Every set of notices, with rows listed or not. With nothing to list the first that applies stands in place of
    /// the rows, alone, but for "No agents found.", which the network notice stands under; with rows listed, each that
    /// may stand under them does, in the same order, and never "No agents found." or "Agents aren't visible yet.".
    @Test func `every set of notices shows what claims least`() throws {
        let order = try AgentsNotice.each()
        for mask in 0 ..< 1 << order.count {
            let given = order.indices.filter { mask & (1 << $0) != 0 }.map { order[$0] }
            let shown = AgentsNotice.shown(Set(given), listsRows: false)
            let isNone = given.first == .empty
            #expect(shown.map(\.notice) == (isNone ? given : Array(given.prefix(1))))
            #expect(shown.map(\.placement) == shown.map { $0.notice == Self.network ? .underTheRows : .inPlaceOfRows })
            let under = AgentsNotice.shown(Set(given), listsRows: true)
            #expect(under.map(\.notice) == given.filter { $0 != .empty && $0 != .notVisibleYet })
            #expect(under.allSatisfy { $0.placement == .underTheRows })
        }
    }

    /// What counts as a row (ruling K2): an agent's, a bot's or a possible agent's. The Apps and macOS rows do not, so
    /// a page with apps online and no agent says "No agents found." in place of the agents' rows, as F3's Empty frame
    /// draws it.
    @Test func `apps and macOS online do not count as rows`() throws {
        let appsOnlyPage = false
        #expect(AgentsNotice.shown([.empty], listsRows: appsOnlyPage)
            == [Shown(notice: .empty, placement: .inPlaceOfRows)])
        #expect(try Frames.draws("No agents found.", in: AgentsGoldenTests.statesFrame))
    }

    /// The owner's decision of 30 December 2026: only that none was found has other words over the apps with an agent
    /// inside. It is no notice of its own, so the order is what it was.
    @Test func `over the apps with an agent inside only No agents found reads otherwise`() throws {
        #expect(AgentsNotice.empty.headingOverMarkedApps.text == "No agents found outside the apps below.")
        for notice in try AgentsNotice.each() where notice != .empty {
            #expect(notice.headingOverMarkedApps == notice.heading)
        }
    }
}
