// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What a list by program keeps and says of the programs that do not show in it (views.md §15.9), through the feed's
/// own keeper.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkProgramFoldTests {
    typealias Programs = NetworkProgramsTests

    /// The view knows by its number that a row is open. So a program that others push under the fold has the number it
    /// had when "Show all" brings it back, or when they are gone from before it.
    @Test func `a program that folds away and comes back keeps its number`() async throws {
        let twelve = try (0 ..< 12).map { place in
            try Programs.connection(
                by: Programs.subject("program-\(place)"), to: Programs.address(1),
                from: NetworkDay.at(9, place), until: NetworkDay.at(9, 30)
            )
        }
        let busier = try Programs.subject("program-12")
        let pushing = try (UInt8(2) ... 3).map { try Programs.connection(by: busier, to: Programs.address($0)) }
        let source = ScriptedLedger([
            { .onward($0, mark: 1, twelve, coverage: .sampled) },
            { .onward($0, mark: 2, pushing, coverage: .sampled) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let before = try await NetworkDay.programs(LedgerKeeperTests.read(keeper).page).rows
        let folded = try await NetworkDay.programs(LedgerKeeperTests.read(keeper).page).rows
        let opened = try await NetworkDay.programs(#require(keeper.page(isOpen: true)).page).rows
        let last = try #require(before.last)
        #expect(last.name.spoken == "program-11" && before.count == 12)
        #expect(folded.first?.name.spoken == "program-12" && !folded.map(\.id).contains(last.id))
        #expect(opened.count == 13 && opened.last?.name.spoken == "program-11" && opened.last?.id == last.id)
        #expect(Set(opened.map(\.id)).count == 13)
    }

    /// A place names 32 programs. With one more, a program that connected nowhere else is on no list, and only this
    /// line says that there may be one.
    @Test(arguments: [(32, [String]()), (33, ["Some apps that connected may not be listed here."])])
    func `a list that may leave programs out says so`(_ programs: Int, _ notListed: [String]) async throws {
        let inputs = try (0 ..< programs).map { try Programs.connection(by: Programs.subject("program-\($0)")) }
        let list = try await Programs.list(inputs)
        #expect(list.notListed == notListed && list.fold?.showAll == "Show all 32")
    }
}
