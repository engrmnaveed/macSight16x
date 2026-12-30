// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// No page is told where a browser connected (`../decisions.md` #98, store.md §15.12), though the store has it still.
/// Each connection in here was stored with its place, since nothing said then that it was a browser's.
@Suite(.timeLimit(.minutes(25)))
struct StoredDayBrowserTests {
    /// How a connection turns out to be a browser's by a list that names more than the one it was stored by.
    enum Joining: CaseIterable {
        /// The app that made it joins the list.
        case app
        /// The program its session was recognized by does: that of an agent the person added, by the app it is in, and
        /// that of an agent of the registry, by its signature.
        case addedAgent, registeredAgent

        func attribution() throws -> FlowAttribution {
            let process = try Made.process(5001)
            return switch self {
            case .app: try Made.app("/Applications/Browser.app", process: process)
            case .addedAgent: try agent(
                    AgentKey(rawValue: AgentKey.toldPrefix + "example"), at: "/Applications/Browser.app/Contents/agent",
                    process
                )
            case .registeredAgent: try agent(
                    Made.root().agent, at: Made.rootPath, signed: "com.example.browser.helper", process
                )
            }
        }

        private func agent(
            _ key: AgentKey,
            at path: String,
            signed identifier: String = "com.example.agent",
            _ process: FlowProcess
        ) throws -> FlowAttribution {
            let root = SessionRoot(process: Made.processKey(4000), agent: key, rule: .codeSignature)
            let program = Made.program(
                of: root, path: .known(ObservedString(path)),
                signing: .known(Made.signing(identifier, team: "BROWSERTEAM"))
            )
            return try Made.agent(root, program: program, process: process)
        }

        /// What the page says of the place in its stead: Sight keeps none of a browser, or of a session it treats as
        /// one.
        var place: Destination {
            self == .app ? .ofBrowser : .ofBrowsersSession
        }
    }

    /// Whom a renamed copy of a listed browser's program connects for.
    enum Copy: CaseIterable {
        case itself, macOS

        func attribution(_ program: MadeProgram) throws -> FlowAttribution {
            let actor: AttributedActor = self == .itself ? .program(path: ObservedString(program.path)) : .system
            return try Made.attribution(of: actor, process: program.process(5001))
        }

        var place: Destination {
            self == .itself ? .ofBrowser : .notKept
        }
    }

    private static let nobody = BrowserList(bundlePaths: [], signatures: [])

    // MARK: - The three ways

    /// The page has the longer list. Whether the store was told of it already, and has cleared by it, changes nothing.
    @Test(arguments: Joining.allCases, [(false, false), (false, true), (true, false), (true, true)])
    func `one that joins the list is not told with its place`(
        joining: Joining,
        state: (isOver: Bool, isStoreTold: Bool)
    ) async throws {
        let fixture = try await Self.fixture(Self.nobody)
        let flow = try MadeFlow.seen(1, at: 5, to: 1, joining.attribution())
        try await fixture.write((state.isOver ? flow.ended(at: 9) : flow).opened(fixture.looks))
        try await fixture.look(at: 60)
        var before = Self.page(of: fixture, Self.nobody)
        try await before.read(at: Made.time(60))
        #expect(before.remotes == Array(repeating: .known(Made.address(1)), count: 2))

        if state.isStoreTold {
            try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        }
        var page = Self.page(of: fixture, MadeProgram.browsers)
        try await page.read(at: Made.time(60))
        try Self.expect(page, has: [joining.place])
        #expect(page.connections.last?.end?.time == (state.isOver ? Made.time(9) : nil))
    }

    /// The process connects, its signature is read, and it connects again. The first connection has its place in the
    /// store until the store looks for such programs again, which is once a day.
    @Test(arguments: Copy.allCases, [false, true])
    func `one whose signature is read later is not told with its place`(copy: Copy, isOver: Bool) async throws {
        let fixture = try await Self.fixture(MadeProgram.browsers)
        let first = try MadeFlow.seen(1, at: 5, to: 1, copy.attribution(.copyUnread))
        try await fixture.write((isOver ? first.ended(at: 9) : first).opened(fixture.looks))
        let second = try MadeFlow.seen(2, at: 20, to: 2, copy.attribution(.copy))
        try await fixture.write(second.opened(fixture.looks, farEndNotKept: true))
        try await fixture.look(at: 60)
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [false, true])

        var page = Self.page(of: fixture, MadeProgram.browsers)
        try await page.read(at: Made.time(60))
        try Self.expect(page, has: [copy.place, copy.place])
    }

    /// What a page was told while nothing said that it was a browser's stays until the connection's own row changes:
    /// a signature is read of the process, whose connections nothing tells the page to look at again.
    @Test(arguments: Copy.allCases)
    func `a page that was told a place loses it with the store`(copy: Copy) async throws {
        let fixture = try await Self.fixture(MadeProgram.browsers)
        let first = try MadeFlow.seen(1, at: 5, to: 1, copy.attribution(.copyUnread))
        try await fixture.write(first.opened(fixture.looks))
        try await fixture.look(at: 15)
        var page = Self.page(of: fixture, MadeProgram.browsers)
        try await page.read(at: Made.time(15))
        #expect(page.remotes.last == .known(Made.address(1)))

        let second = try MadeFlow.seen(2, at: 20, to: 2, copy.attribution(.copy))
        try await fixture.write(second.opened(fixture.looks, farEndNotKept: true))
        try await fixture.look(at: 60)
        try await page.read(at: Made.time(60))
        #expect(page.books == 1 && page.remotes.contains(.known(Made.address(1))))

        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        try await page.read(at: Made.time(61))
        #expect(page.books == 2)
        try Self.expect(page, has: [copy.place, copy.place])
    }

    // MARK: - What stays told

    /// What an agent or a bot does is its own, whatever program does it. A browser it starts is told as the agent's,
    /// with its place.
    @Test(arguments: [SessionKind.agent, .bot], [
        MadeProgram.helper.path, "/Applications/Browser.app/Contents/MacOS/Browser",
    ])
    func `a browser in an agent's session is told as the agent's, with its place`(
        kind: SessionKind,
        path: String
    ) async throws {
        let fixture = try await Self.fixture(MadeProgram.browsers)
        let process = try FlowProcess(
            key: Made.processKey(5001),
            path: .known(ObservedString(path)),
            name: .known(ObservedString("example")),
            signing: .known(Made.signing("com.example.browser.helper", team: "BROWSERTEAM")),
            parent: .unknown(.notReported),
            account: .known(.person)
        )
        let agent = try Made.agent(process: process, kind: kind, registryName: ObservedString("Example Agent"))
        try await fixture.write(MadeFlow.seen(1, at: 5, to: 1, agent).opened(fixture.looks))
        try await fixture.look(at: 60)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)

        var page = Self.page(of: fixture, MadeProgram.browsers)
        try await page.read(at: Made.time(60))
        #expect(page.remotes == Array(repeating: .known(Made.address(1)), count: 2))
        let told = try #require(page.connections.last)
        #expect(told.destination.naming == .address(Made.address(1).address, nameUnknown: .notCovered))
        #expect(told.subject.name == .observed(ObservedString("Example Agent")))
        #expect(told.subject.kind == (kind == .agent ? .agent : .bot) && told.subject.session != nil)
    }

    /// Nobody hides a program by putting it into a browser, or by having the browser start it. It has a row of its own
    /// with where it connected, and the browser's has nowhere (store.md §15.9).
    @Test func `somebody's program in a browser has a row with its places, and the browser's has none`() async throws {
        let fixture = try await Self.fixture(PlaceProgram.browsers)
        let programs = [PlaceProgram.planted, .tool, .own]
        for (number, program) in zip(UInt8(1)..., programs) {
            let who = try program.attribution(as: program == .own ? .app : .itself, 5000 + Int32(number))
            let flow = try MadeFlow.seen(number, at: Double(number), to: number, who)
            try await fixture.write(flow.opened(fixture.looks, farEndNotKept: program == .own))
        }
        try await fixture.look(at: 60)
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        var page = Self.page(of: fixture, PlaceProgram.browsers)
        try await page.read(at: Made.time(60))

        var ledger = DestinationLedger(start: Made.time(0), scope: .wholeDay)
        ledger.apply(page.inputs)
        let rows = LedgerByProgram(ledger.day(at: Made.time(60))).programs.map { row in
            (name: row.user.subject.name, places: row.places.map(\.destination.naming), ofBrowser: row.ofBrowser)
        }
        #expect(rows.count == 3)
        for (number, name) in [(UInt8(1), "planted"), (2, "tool")] {
            let row = try #require(rows.first { $0.name == .observed(ObservedString(name)) })
            #expect(row.places == [.address(Made.address(number).address, nameUnknown: .notCovered)], "\(name)")
            #expect(row.ofBrowser == 0, "\(name)")
        }
        let browser = try #require(rows.first { $0.name == .observed(ObservedString("Browser")) })
        #expect(browser.places.isEmpty && browser.ofBrowser == 1)
    }

    // MARK: - Helpers

    /// A store that was told of some browsers, with a run that looks.
    private static func fixture(_ browsers: BrowserList) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: browsers)
        return fixture
    }

    private static func page(of fixture: FlowStoreFixture, _ browsers: BrowserList) -> ToldPage {
        let names = DayNames(agents: [], browsers: browsers)
        return ToldPage(StoredDays(store: fixture.store, sources: [.sampling], names: names) { _ in Made.time(0) })
    }

    /// Holds that nothing a page was told says where a connection went, and what it was told in its stead, by
    /// connection.
    private static func expect(_ page: ToldPage, has places: [Destination]) throws {
        #expect(!page.connections.isEmpty && page.telling?.unreadable == 0)
        #expect(page.remotes.allSatisfy { $0 == .unknown(.notReported) })
        let told = Dictionary(grouping: page.connections, by: \.id).values.sorted { $0[0].firstSeen < $1[0].firstSeen }
        #expect(told.compactMap(\.last?.destination) == places)
        #expect(told.allSatisfy { records in records.allSatisfy { $0.destination == records[0].destination } })
        // A first contact would say that it was a place Sight knows.
        #expect(page.connections.allSatisfy { $0.firstContact.forActor == .unknown(.notReported) })
        #expect(page.connections.allSatisfy { $0.firstContact.forMac == .unknown(.notReported) })
    }
}

private extension ToldPage {
    /// The far end of each connection it was told of.
    var remotes: [Observed<Endpoint>] {
        connections.map(\.remote)
    }
}
