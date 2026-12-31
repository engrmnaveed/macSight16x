// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// The list of browsers as it is made over the table that lasts (store.md §19.1), where the person's own browser is
/// another build today than the one it was kept with. The table keeps the signature it learned, so a list that went by
/// the table alone would take the browser's own programs for somebody else's, and where the person browses would be
/// stored. Every app is made up.
struct PersonsBrowserListTests {
    enum Standing: CaseIterable {
        case isDefault, wasDefault, added
    }

    /// What is at the browser's place today. It was kept signed by the first team.
    enum Today: CaseIterable {
        case unchanged, signedAdHoc, ofAnotherTeam, anotherApp, inAnUpdate, unread

        var signing: SigningIdentity? {
            switch self {
            case .unchanged: Self.signing()
            case .signedAdHoc: Self.signing(team: nil, isAdHoc: true, validity: .validWithoutAppleAnchor)
            case .ofAnotherTeam: Self.signing(team: "EXAMPLETM2")
            case .anotherApp: Self.signing("com.example.next", team: "EXAMPLETM2")
            case .inAnUpdate: Self.signing(validity: .invalid)
            case .unread: nil
            }
        }

        /// Who signs there today, or `nil` where nobody can tell. As long as nothing shows the app to be another one
        /// than was kept, that is who signed the one that was.
        var team: String? {
            switch self {
            case .unchanged, .inAnUpdate, .unread: "EXAMPLETM1"
            case .ofAnotherTeam, .anotherApp: "EXAMPLETM2"
            case .signedAdHoc: nil
            }
        }

        static func signing(
            _ identifier: String = "com.example.web",
            team: String? = "EXAMPLETM1",
            isAdHoc: Bool = false,
            validity: SignatureValidity = .anchoredToApple
        ) -> SigningIdentity {
            SigningIdentity(
                signingIdentifier: ObservedString(identifier),
                teamIdentifier: team.map { ObservedString($0) },
                isPlatformBinary: false,
                isAdHoc: isAdHoc,
                validity: validity
            )
        }
    }

    /// A Mac with one app, which may be the default browser.
    private struct OneApp: InstalledApps {
        let app: InstalledApp
        let isDefault: Bool

        func defaultBrowser() async -> DefaultBrowser {
            isDefault ? .app(app) : .notNamed
        }

        func copies(of identifier: ObservedString) async -> [InstalledApp] {
            app.signing?.signingIdentifier == identifier ? [app] : []
        }

        func currentApp(at place: ObservedString) async -> InstalledApp? {
            place == app.place ? app : nil
        }
    }

    private static let place = "/Applications/Example Web.app"

    private static func app(_ signing: SigningIdentity?) -> InstalledApp {
        InstalledApp(
            place: ObservedString(place),
            name: ObservedString("Example Web"),
            program: ObservedString(place + "/Contents/MacOS/Example Web"),
            signing: signing
        )
    }

    /// With no browser of Sight's own and no agent.
    private static func shipped() throws -> ShippedLists {
        let file = #"{"schema": 1, "kind": "browsers", "sequence": 1, "updated": "2026-12-29", "browsers": []}"#
        return try ShippedLists(
            pair: AgentsAndBrowsers(
                bundledBytes: [], compiledDigest: CompiledDigests.agents, accepted: AcceptedDataFiles(),
                bundledBrowsers: []
            ),
            browsers: BrowserCatalog(decoding: Array(file.utf8))
        )
    }

    /// The list for a Mac where the browser was kept as it was, and is something else today.
    private static func list(_ standing: Standing, _ today: Today) async throws -> (list: BrowserList, rows: Int) {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let table = PersonsBrowserStore(database: flows.database, clock: ManualStoreClock(wall: Made.time(0)))
        let before = try #require(BrowserApp(app(Today.unchanged.signing)))
        try await table.keep(before, as: standing == .added ? .added : .defaultBrowser)
        let apps = OneApp(app: app(today.signing), isDefault: standing == .isDefault)
        let made = try await BrowserListMaker(shipped: shipped(), persons: table, apps: apps).make()
        #expect(made.apps.allSatisfy { !$0.isMissing })
        return try await (made.list, table.browsers().count)
    }

    private static func keeps(_ path: String, _ signing: SigningIdentity?, _ list: BrowserList) -> Bool {
        list.keepsFarEnds(
            ofProgramAt: .known(ObservedString(path)), signing: signing.map { .known($0) } ?? .unknown(.notReported)
        )
    }

    @Test(arguments: Standing.allCases, Today.allCases)
    func `the programs of the browser that is there today are the browser's`(
        standing: Standing, today: Today
    ) async throws {
        let (list, rows) = try await Self.list(standing, today)
        let own = Self.place + "/Contents/MacOS/Example Web"
        let helper = Self.place + "/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        #expect(!Self.keeps(own, today.signing, list))
        var helpers = today.signing
        helpers?.signingIdentifier = ObservedString("com.example.web.helper")
        #expect(!Self.keeps(helper, helpers, list))
        #expect(!Self.keeps(helper, Today.signing("com.example.web.helper"), list), "nor are those it was kept with")
        // A program that somebody put there is told from the browser's, also where putting it there broke the browser's
        // seal. Only where nobody can tell who signs there today it is not.
        let stranger = Today.signing("com.example.stranger", team: "EXAMPLETM3")
        #expect(Self.keeps(helper, stranger, list) == (today.team != nil))
        #expect(rows == (standing == .isDefault && today.team == "EXAMPLETM2" ? 2 : 1))
    }

    /// It was being updated, or could not be read, when it came to the list. The table has it as one that nobody is
    /// known to sign until a list is made while it can be read.
    @Test(arguments: [PersonsBrowser.Ground.added, .defaultBrowser], [Today.inAnUpdate, .unread])
    func `a browser that was kept unread learns its signature from the next list`(
        ground: PersonsBrowser.Ground, first: Today
    ) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let table = PersonsBrowserStore(database: flows.database, clock: ManualStoreClock(wall: Made.time(0)))
        // It was added by the name that it calls itself. Looked up at its place later, it has its folder's.
        let found = Self.app(first.signing)
        let added = InstalledApp(
            place: found.place, name: ObservedString("Web, by Example"), program: found.program, signing: found.signing
        )
        let before = try await table.keep(#require(BrowserApp(added)), as: ground)
        #expect(before.app.signature == nil)
        let helper = Self.place + "/Contents/Helpers/helper"
        let stranger = Today.signing("com.example.stranger", team: "EXAMPLETM3")
        for (today, isKnown) in [(first, false), (.unchanged, true), (first, true)] {
            let apps = OneApp(app: Self.app(today.signing), isDefault: false)
            let list = try await BrowserListMaker(shipped: Self.shipped(), persons: table, apps: apps).make().list
            #expect(Self.keeps(helper, stranger, list) == isKnown, "\(today)")
            #expect(!Self.keeps(helper, Today.signing("com.example.web.helper"), list), "\(today)")
            let rows = try await table.browsers()
            #expect(rows.map(\.id) == [before.id] && rows.map(\.ground) == [ground])
            #expect(rows.map(\.app.name) == [added.name], "\(today)")
            #expect(rows.map(\.app.signature?.teamIdentifier) == [isKnown ? "EXAMPLETM1" : nil], "\(today)")
        }
    }

    // MARK: - A default browser that is not called an app

    /// What the reader lets through of a folder that is not called an app: one with a `Contents` that passes the strict
    /// check whole, and so has the signature of a team (`LiveAppReaderTests`). From there to what is cleared: its own
    /// programs, and any there with no signature that could be read and confirmed. The session seam names each by its
    /// own path there.
    @Test func `a default browser in a folder that is not called an app is cleared as one, and no planted program`(
    ) async throws {
        let folder = "/opt/example/Example Web"
        let fixture = try await FlowStoreFixture.make()
        // The first four are cleared.
        let programs: [(name: String, signing: FlowFact<SigningIdentity>)] = [
            ("MacOS/Example Web", .known(Today.signing())),
            ("Helpers/helper", .known(Today.signing("com.example.web.helper"))),
            ("Helpers/unread", .unknown(.notReported)),
            ("Helpers/unsigned", .known(.ofNobody)),
            ("Helpers/planted", .known(Today.signing("com.example.stranger", team: "EXAMPLETM3"))),
        ]
        let flows = try programs.enumerated().map { number, program in
            let path = ObservedString(folder + "/Contents/" + program.name)
            let process = try Made.process(5001 + Int32(number)).with(path: .known(path), signing: program.signing)
            let who = try Made.attribution(of: .program(path: path), process: process)
            return try MadeFlow.seen(UInt8(number + 1), at: Double(number), to: UInt8(number + 1), who)
        }
        try await fixture.open(flows)

        let found = InstalledApp(
            place: ObservedString(folder), name: ObservedString("Example Web"),
            program: ObservedString(folder + "/Contents/MacOS/Example Web"), signing: Today.signing()
        )
        let table = PersonsBrowserStore(database: fixture.flows.database, clock: ManualStoreClock(wall: Made.time(0)))
        for isDefault in [true, false] {
            // It stays on the list once another is the default browser.
            let apps = OneApp(app: found, isDefault: isDefault)
            let made = try await BrowserListMaker(shipped: Self.shipped(), persons: table, apps: apps).make()
            #expect(made.apps.map(\.app.place) == [ObservedString(folder)])
            await #expect(throws: FlowSinkError.browsersNotNamed) {
                try await fixture.store.scrubFarEnds(of: made.list)
            }
            let result = try await fixture.store.scrubFarEnds(of: made.list.union(Made.unrelated))
            #expect(result.connections == (isDefault ? 4 : 0))
            for (number, flow) in flows.enumerated() {
                let record = try await fixture.record(flow)
                #expect(record.facts.isFarEndNotKept == (number < 4), "\(programs[number].name)")
            }
        }
    }

    // MARK: - Another app at the browser's place

    /// Whoever puts an app of their own there gets its place, and not its program wherever it is. A default browser is
    /// the person's under its new signature as well.
    @Test(arguments: Standing.allCases)
    func `an app that took a browser's place is covered there and nowhere else`(standing: Standing) async throws {
        let (list, _) = try await Self.list(standing, .anotherApp)
        #expect(Self.keeps("/opt/example/next", Today.anotherApp.signing, list) == (standing != .isDefault))
        #expect(!Self.keeps("/opt/example/web", Today.unchanged.signing, list))
    }
}
