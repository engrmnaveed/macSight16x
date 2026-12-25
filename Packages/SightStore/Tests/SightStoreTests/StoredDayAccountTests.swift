// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Whose account a connection is told as, from what a real file has of its process (`../decisions.md` #62 a, store.md
/// §15.12).
@Suite(.timeLimit(.minutes(25)))
struct StoredDayAccountTests {
    /// A process whose program is known, with the account the store is to have.
    private static func process(_ pid: Int32, _ account: FlowFact<FlowAccount>) throws -> FlowProcess {
        let known = try Made.process(pid)
        return try FlowProcess(
            key: known.key, path: known.path, name: known.name, signing: known.signing, parent: known.parent,
            account: account
        )
    }

    private static let accounts: [FlowFact<FlowAccount>] = [
        .known(.person), .known(.another), .unknown(.notCovered), .unknown(.notReported),
    ]

    private static func page(of fixture: FlowStoreFixture) -> ToldPage {
        let names = DayNames(agents: [], browsers: BrowserList(bundlePaths: [], signatures: []))
        return ToldPage(StoredDays(store: fixture.store, sources: [.sampling], names: names) { _ in Made.time(0) })
    }

    /// The records of a connection that a page was told.
    private static func told(_ page: ToldPage, _ flow: MadeFlow) -> [ConnectionActivity] {
        page.connections.filter { $0.id == flow.id }
    }

    // MARK: - By the row

    /// The same process, seen by the source that reads every process and by the one that reads the person's alone.
    @Test(arguments: accounts)
    func `it is another's only by a row that says so, of a source that reads every process`(
        account: FlowFact<FlowAccount>
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let exact = try MadeFlow.exact(1, Made.app(process: Self.process(5001, account)))
        let looked = try MadeFlow.seen(2, at: 5, Made.app(process: Self.process(5002, account)))
        try await fixture.write(exact.opened(fixture.exact), looked.opened(fixture.looks))
        try await fixture.look(at: 60)
        #expect(try await fixture.records().compactMap(\.attribution.process?.account) == [account, account])

        var page = Self.page(of: fixture)
        try await page.read(at: Made.time(60))
        #expect(page.telling?.unreadable == 0)
        let (byEach, byLooks) = (Self.told(page, exact), Self.told(page, looked))
        #expect(!byEach.isEmpty && !byLooks.isEmpty)
        #expect(byLooks.allSatisfy { $0.subject.account == .person })
        let isAnothers = account == .known(.another)
        #expect(byEach.allSatisfy { $0.subject.account == (isAnothers ? .another : .person) })
        // The file has the name, whoever's it is. Another's is told by its address.
        #expect(try await fixture.records().first?.facts.hostName.isKnown == true)
        #expect(byEach.allSatisfy { $0.destination.namesNoSite == isAnothers })
        #expect(byEach.allSatisfy { $0.remote == .known(Made.address(7)) })
    }

    // MARK: - Known late

    /// Whose process it is came with its second connection. That changes the row of the process and not that of the
    /// first connection, so a page that is open goes on with what it was told until that one changes. One that is
    /// opened then has it right.
    @Test func `an account that is known late is told once the connection's own row changes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var first = try MadeFlow.exact(1, Made.app(process: Self.process(5001, .unknown(.notReported))))
        try await fixture.write(first.opened(fixture.exact))
        try await fixture.look(at: 15)
        var page = Self.page(of: fixture)
        try await page.read(at: Made.time(15))
        #expect(Self.told(page, first).allSatisfy { $0.subject.account == .person && !$0.destination.namesNoSite })

        var second = try MadeFlow.exact(2, Made.app(process: Self.process(5001, .known(.another))))
        (second.firstSeen, second.lastSeen) = (20, 20)
        try await fixture.write(second.opened(fixture.exact))
        try await fixture.look(at: 60)
        try await page.read(at: Made.time(60))
        #expect(page.books == 1)
        #expect(Self.told(page, second).allSatisfy { $0.subject.account == .another && $0.destination.namesNoSite })
        var later = Self.page(of: fixture)
        try await later.read(at: Made.time(60))
        #expect(later.connections.allSatisfy { $0.subject.account == .another && $0.destination.namesNoSite })

        first.lastSeen = 70
        try await fixture.write(first.updated())
        try await fixture.look(at: 90)
        try await page.read(at: Made.time(90))
        #expect(page.books == 2 && Self.told(page, first).last?.lastSeen == Made.time(70))
        #expect(page.connections.allSatisfy { $0.subject.account == .another && $0.destination.namesNoSite })
    }
}
