// SPDX-License-Identifier: Apache-2.0

@testable import SightExplain
import Testing

/// Where the Agents list's notices stand, and which are shown when several apply (the lead's rulings F3 on the review,
/// K2 on the check and P1 on the list's view). The order is held here, not by each page maker.
struct AgentsNoticeTests {
    typealias Shown = AgentsNotice.Shown

    static let network = AgentsNotice.possibleAgentsNeedNetworkVisibility

    /// Ruling F3: a notice says where it stands. In place of the rows only when there is nothing to list; when
    /// recognized agents are listed, the possible agents' notice is a line under the list. Ruling P1: that notice never
    /// stands in place of the rows, since agents can be found without network visibility.
    @Test func `a notice stands in place of the rows only when there is nothing to list`() {
        #expect(Self.network.placement(listsRows: true) == .underTheRows)
        #expect(Self.network.placement(listsRows: false) == .underTheRows)
        #expect(AgentsNotice.registryRefused.placement(listsRows: true) == .underTheRows)
        #expect(AgentsNotice.registryRefused.placement(listsRows: false) == .inPlaceOfRows)
        // "No agents found." and "Agents aren't visible yet." are for a page with nothing to list, and only then.
        for notice in [AgentsNotice.empty, .notVisibleYet] {
            #expect(notice.placement(listsRows: false) == .inPlaceOfRows)
            #expect(notice.placement(listsRows: true) == nil)
        }
    }

    /// Ruling K2: with nothing to list, the notice that claims least stands in place of the rows, so "Agents aren't
    /// visible yet." is never joined by the network notice, which would imply that recognized agents would then
    /// appear; with rows listed, the notices that may stand under them do, in the same order.
    @Test func `the notices shown, and where, when several apply`() {
        #expect(AgentsNotice.shown([.notVisibleYet, Self.network], listsRows: false)
            == [Shown(notice: .notVisibleYet, placement: .inPlaceOfRows)])
        #expect(AgentsNotice.shown([.registryRefused, Self.network, .empty], listsRows: false)
            == [Shown(notice: .registryRefused, placement: .inPlaceOfRows)])
        #expect(AgentsNotice.shown(Set(AgentsNotice.allCases), listsRows: true) == [
            Shown(notice: .registryRefused, placement: .underTheRows),
            Shown(notice: Self.network, placement: .underTheRows),
        ])
        #expect(AgentsNotice.shown([], listsRows: false).isEmpty)
        #expect(AgentsNotice.shown([.empty, .notVisibleYet], listsRows: true).isEmpty)
    }

    /// Ruling P1, the later one: with no agent running and only possible agents not findable, agents can be found and
    /// none was. The page says so, with the network notice under it, whether or not the caller names both.
    @Test(arguments: [[AgentsNotice.empty, network], [network]])
    func `with only possible agents not findable, No agents found stands and the notice is under it`(
        _ notices: [AgentsNotice]
    ) {
        #expect(AgentsNotice.shown(Set(notices), listsRows: false) == [
            Shown(notice: .empty, placement: .inPlaceOfRows), Shown(notice: Self.network, placement: .underTheRows),
        ])
    }

    /// Every set of notices, with rows listed or not. With nothing to list exactly one stands in place of the rows, the
    /// first that applies of "Agents aren't visible yet.", the registry's and "No agents found.", and the network
    /// notice stands under that last one alone; with rows listed, each that may stand under them, in that order, and
    /// never "No agents found." or "Agents aren't visible yet.".
    @Test func `every set of notices shows what claims least`() {
        let order: [AgentsNotice] = [.notVisibleYet, .registryRefused, Self.network, .empty]
        #expect(Set(order) == Set(AgentsNotice.allCases))
        for mask in 0 ..< 16 {
            let notices = Set(order.indices.filter { mask & (1 << $0) != 0 }.map { order[$0] })
            let shown = AgentsNotice.shown(notices, listsRows: false)
            let unread = order.prefix(2).first(where: notices.contains)
            if let unread {
                #expect(shown == [Shown(notice: unread, placement: .inPlaceOfRows)])
            } else {
                #expect(shown.first == (notices.isEmpty ? nil : Shown(notice: .empty, placement: .inPlaceOfRows)))
                let under = Shown(notice: Self.network, placement: .underTheRows)
                #expect(Array(shown.dropFirst()) == (notices.contains(Self.network) ? [under] : []))
            }
            #expect(shown.count(where: { $0.placement == .inPlaceOfRows }) == (notices.isEmpty ? 0 : 1))
            let under = AgentsNotice.shown(notices, listsRows: true)
            let expected = order.filter { notices.contains($0) && $0 != .empty && $0 != .notVisibleYet }
            #expect(under.map(\.notice) == expected)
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
}
