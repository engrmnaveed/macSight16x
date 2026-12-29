// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a page is told of a connection whose rows hold a code this version does not know (store.md §15.7 and §15.12):
/// the connection, and no more of it than is known.
@Suite(.timeLimit(.minutes(25)))
struct StoredDayUnknownCodeTests {
    private static func page(
        of fixture: FlowStoreFixture,
        _ browsers: BrowserList = BrowserList(bundlePaths: [], signatures: [])
    ) async throws -> ToldPage {
        let names = DayNames(agents: [], browsers: browsers)
        var page = ToldPage(StoredDays(store: fixture.store, sources: [.sampling], names: names) { _ in Made.time(0) })
        try await page.read(at: Made.time(60))
        return page
    }

    /// The page has every connection still. It has no words for one of which nobody says where it went, and counts
    /// that as one it could not read, as it does of any such connection.
    @Test(arguments: UnknownFact.all)
    func `the connection is told, and none is lost`(fact: UnknownFact) async throws {
        let fixture = try await StoredFlow.stored()
        let before = try await Self.page(of: fixture)
        #expect(before.telling?.unreadable == 0)
        try await fixture.damage(fact.testDescription)
        let now = try await Self.page(of: fixture)
        let isWithoutPlace = ["flow.remote_unknown", "flow.destination_unknown"].contains(fact.column)
            && fact.flow != .browsers
        #expect(now.telling?.unreadable == (isWithoutPlace ? 1 : 0))
        let id = try fact.flow.made().id
        let told = now.connections.filter { $0.id == id }
        #expect(told.isEmpty == isWithoutPlace)
        #expect(now.connections.filter { $0.id != id } == before.connections.filter { $0.id != id })

        // Where a session's program or an actor's key is not known, nothing says that it was no browser.
        let mayBeBrowsers = fact.column.hasPrefix("session.root_")
            || fact.column == "actor.key_kind" && fact.flow == .apps
        if mayBeBrowsers {
            #expect(told.allSatisfy { $0.remote == .unknown(.notReported) && $0.destination == .notKept })
        }
        // An agent whose rule is not known has the name that is stored with it, and no rule is said.
        if fact.column == "session.rule" {
            #expect(told.allSatisfy { $0.subject.basis.rule == nil })
        }
    }

    /// A copy of a browser's program under another name is known by its signature alone. That its check is not known
    /// does not make it another program, so where it connected is still not told.
    @Test func `a browser is known by a signature whose check is not known`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let copy = try Made.attribution(of: .system, process: MadeProgram.copy.process(5001))
        try await fixture.write(MadeFlow.seen(1, at: 5, copy).opened(fixture.looks))
        try await fixture.look(at: 60)
        try await fixture.damage("UPDATE process SET validity = 9")
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [false], "the store has it still")
        let page = try await Self.page(of: fixture, MadeProgram.browsers)
        #expect(!page.connections.isEmpty && page.telling?.unreadable == 0)
        #expect(page.connections.allSatisfy { $0.remote == .unknown(.notReported) && $0.destination == .notKept })
    }
}
