// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The registry knows a program in an app. Only its tool connects, from outside the app.
struct RegistryBrowserSessionTests {
    private static let flow = PipelineFlow(1, of: ToldLife.tool)

    enum Listing: CaseIterable {
        case own, defaultBrowser, added, otherProgram, opensLinks

        var browsers: BrowserList {
            let app = ObservedString(ListedLife.app)
            let other = self == .otherProgram
            let signature = BrowserSignature(
                teamIdentifier: "EXAMPLETM2", signingIdentifier: other ? "com.example.web" : "com.example.web-agent",
                programName: other ? "web" : "web-agent"
            )
            switch self {
            case .own: return ListedLife.longerList
            case .defaultBrowser, .otherProgram:
                return BrowserList(
                    defaultBrowser: app, bundlePaths: [], signer: .team("EXAMPLETM2"),
                    signatures: [], personsSignatures: .init(ofDefault: [signature])
                )
            case .added:
                return BrowserList(
                    bundlePaths: [app], signer: .team("EXAMPLETM2"),
                    signatures: [], personsSignatures: .init(ofAdded: [signature])
                )
            case .opensLinks: return ListedLife.list
            }
        }
    }

    private static func connected(_ listing: Listing = .opensLinks) async throws
        -> (FlowStoreFixture, SessionSnapshot)
    {
        let agent = ToldLife.Agent(path: ListedLife.app + "/Contents/MacOS/web-agent", signature: ListedLife.signature)
        let seam = try ToldLife.seam(of: [agent], ToldRecognizer(ListedLife.registry(), answers: [:]))
        let snapshot = seam.snapshot()
        let fixture = try await FlowStoreFixture.make()
        var bench = StoreBench(fixture.store, [], browsers: listing.browsers)
        bench.seam = seam
        await bench.subscribe([flow], sessions: snapshot.sessions)
        await bench.pass(20)
        let record = try await bench.record(flow)
        #expect(record.attribution.session?.agent == AgentKey(rawValue: "example-web-agent"))
        #expect(bench.core.counts.changesRefused == 0)
        #expect(fixture.store.farEndsLeftOut == 0)
        return (fixture, snapshot)
    }

    @Test(arguments: Listing.allCases)
    func `the tool keeps a place only if its session is no browser's`(listing: Listing) async throws {
        let (fixture, _) = try await Self.connected(listing)
        let record = try #require(await fixture.records().first)
        let keeps = listing == .opensLinks || listing == .otherProgram
        #expect(record.facts.remote == (keeps ? .known(Self.flow.remote) : .unknown(.notKept)))
        #expect(try await fixture.number("SELECT count(*) FROM contact") == (keeps ? 1 : 0))
    }

    @Test(arguments: [true, false])
    func `a new default clears the session of its own program alone`(sameProgram: Bool) async throws {
        let (fixture, _) = try await Self.connected()
        try await fixture.rollOnly()
        let before = try await fixture.contents()
        let record = try #require(await fixture.records().first)
        #expect(record.facts.remote == .known(Self.flow.remote))
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 1)
        #expect(try await fixture.number("SELECT count(*) FROM destination WHERE id <> 1") == 1)
        #expect(try await fixture.number("SELECT count(*) FROM flow_minute WHERE destination <> 1") == 1)
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour WHERE class <> 3") == 1)

        let listing: Listing = sameProgram ? .defaultBrowser : .otherProgram
        let result = try await fixture.store.scrubFarEnds(of: listing.browsers)
        #expect(result.connections == (sameProgram ? 1 : 0))
        guard sameProgram else {
            let after = try await fixture.contents()
            for table in ["flow", "contact", "destination", "flow_minute", "flow_hour"] {
                #expect(after[table] == before[table], "\(table)")
            }
            return
        }
        let cleared = try #require(await fixture.records().first)
        #expect(cleared.facts == record.facts.farEndNotKept())
        #expect(cleared.attribution == record.attribution)
        #expect(cleared.firstContact.forActor == .unknown(.notKept))
        #expect(cleared.firstContact.forMac == .unknown(.notKept))
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 0)
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]])
        #expect(try await fixture.rows("SELECT destination, connections FROM flow_minute") == [["1", "1"]])
        #expect(try await fixture.rows("SELECT class, service_key, connections FROM flow_hour") == [["3", "NULL", "1"]])
    }

    /// Even before the store clears, both readings have the agent and the connection, with no place to show.
    @Test func `the session page and Agents say why the default browser has no places`() async throws {
        let (fixture, snapshot) = try await Self.connected()
        let registry = try ListedLife.registry().registry
        let entry = try #require(registry.entries.first)
        let names = DayNames(agents: registry.entries, browsers: Listing.defaultBrowser.browsers)
        let days = StoredDays(store: fixture.store, sources: [.sampling], names: names) { _ in Made.time(0) }
        let reader = AgentsReader(
            source: days.source(browsers: BrowserSessions()) {
                ObserverState(.observing, since: nil, processesNotRead: .known(0))
            },
            running: RunningSessions(SaidSessions(word: snapshot), personUserID: 501)
        )
        let now = Made.time(20)
        let list = try #require(await reader.reading(at: now))
        let subject = try #require(list.sessions.first?.subject)
        let session = try #require(subject.session)
        let page = try #require(await reader.reading(of: session, at: now))
        #expect(subject.name == .registered(entry))
        #expect(page.session.subject == subject)
        #expect(list.isTreatedAsBrowser(subject))
        #expect(page.unkeptPlaces == .treatedAsBrowser(.defaultBrowser))
        #expect(Sentence.whyTreatedAsBrowser(page.unkeptPlaces)?.text == "It's part of your default browser.")
        for inputs in [list.ledger.inputs(of: subject), page.inputs] {
            var count = 0
            for case let .connection(record) in inputs {
                #expect(record.id == Self.flow.id)
                #expect(!record.remote.isKnown)
                #expect(record.destination.naming == .notKept)
                count += 1
            }
            #expect(count == 1)
        }
    }
}
