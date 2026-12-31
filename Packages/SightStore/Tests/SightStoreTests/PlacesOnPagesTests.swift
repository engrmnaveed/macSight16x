// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// No page is given a place where a browser went, and none says one (`../decisions.md` #98): Activity's timeline,
/// Network, and the Agents list with a session's page and Glance, each told one day of a real store.
///
/// Activity and Network say what they are given here. That a place which the store still has, and may not show, is not
/// given to them is the work of their one source. The agents' pages have the same kind of source, and what they are
/// made of leaves the places of a browser's session out once more by itself (`ActorsLedger`), so of a session's place
/// nothing here says which of the two did it. Each page is first shown to say every place that it may.
@Suite(.timeLimit(.minutes(25)))
struct PlacesOnPagesTests {
    /// The list of browsers comes to name them while a page is open: the app joins it, and the signature. Whether the
    /// store has cleared by that list before the page asks again, or not yet, no place of theirs is left. A page that
    /// is opened then has none either.
    ///
    /// The sampling provider gives addresses alone. The names that the content filter gives are no different.
    @Test(arguments: [ConnectionProviderID.sampling, .contentFilter], [false, true])
    func `no page has a place where a browser went`(source: ConnectionProviderID, isCleared: Bool) async throws {
        let day = try await PlacedDay(by: source)
        var page = try await day.open(by: BrowserList(bundlePaths: [], signatures: []))
        try await page.told.read(at: PlacedDay.now)
        for (name, places) in try await day.places(on: page) {
            #expect(places == name.of(Set(Placed.allCases)), "\(name)")
        }

        try await day.fixture.loseRoots()
        if isCleared {
            try await day.fixture.store.scrubFarEnds(of: PipelineProgram.browsers)
        }
        #expect(try await day.stored() == (isCleared ? Placed.kept : Set(Placed.allCases)))
        for days in page.days {
            await days.change(to: DayNames(agents: [], browsers: PipelineProgram.browsers))
        }
        var opened = try await day.open(by: PipelineProgram.browsers)
        try await page.told.read(at: PlacedDay.now)
        try await opened.told.read(at: PlacedDay.now)
        #expect(page.told.books == 2 && opened.told.books == 1)
        for page in [page, opened] {
            // Each of them is told of all the same.
            #expect(try Set(page.told.connections.compactMap { try Placed($0.id) }) == Set(Placed.allCases))
            #expect(page.told.telling?.unreadable == 0)
            for (name, places) in try await day.places(on: page) {
                #expect(places == name.of(Placed.kept), "\(name)")
            }
        }
    }
}

/// Who connects in the day: each to a place of its own, twice, and one of the two is still open.
private enum Placed: Int, CaseIterable {
    /// Agents' sessions that Sight treats as a browser, by the signature of the program and by the app it is in.
    case signedSession, sessionInApp
    /// Ones that may be a browser's: who signed the program is no longer known, or nothing of it.
    case unsignedSession, unknownSession
    /// The browser, and a program that connects for it from elsewhere.
    case browser, browsersHelper
    /// An agent's session and a bot's, each with a browser that it started.
    case agent, bot

    /// Those whose places are an agent's or a bot's own, and are kept.
    static let kept: Set = [agent, bot]

    static let sessions: Set = [signedSession, sessionInApp, unsignedSession, unknownSession, agent, bot]

    /// The one who made a connection.
    init?(_ id: ConnectionID) throws {
        let found = try Self.allCases.first { who in
            try who.numbers.contains { try MadeFlow($0).id == id }
        }
        guard let found else { return nil }
        self = found
    }

    var numbers: [UInt8] {
        [UInt8(rawValue * 2 + 1), UInt8(rawValue * 2 + 2)]
    }

    var endpoint: Endpoint {
        Made.address(UInt8(101 + rawValue), port: UInt16(8101 + rawValue))
    }

    var host: String {
        "place-\(101 + rawValue).example.net"
    }

    /// Whether a text says anything of its place.
    func isPlaced(in text: String) -> Bool {
        [host, "203.0.113.\(101 + rawValue)", "\(8101 + rawValue)"].contains { text.contains($0) }
    }

    func attribution() throws -> FlowAttribution {
        let pid = Int32(5000 + rawValue)
        return switch self {
        case .signedSession: try MadeRoot.signed.tool(pid)
        case .sessionInApp: try MadeRoot.added.tool(pid)
        case .unsignedSession: try MadeRoot.unsigned.tool(pid)
        case .unknownSession: try MadeRoot.notKnown.tool(pid)
        case .browser: try Made.app(PipelineProgram.browserBundle, process: Self.helper(pid))
        case .browsersHelper: try Made.attribution(
                of: .program(path: ObservedString(Self.helperPath)), process: Self.helper(pid)
            )
        case .agent: try MadeRoot.honest.attribution(of: Self.helper(pid))
        case .bot: try Made.agent(
                Made.root(4300, agent: "example-bot"), process: Self.helper(pid), kind: .bot,
                registryName: ObservedString("Example Bot")
            )
        }
    }

    private static let helperPath = "/Library/Example/web-helper"

    /// A process of the program that connects for the browser.
    private static func helper(_ pid: Int32) throws -> FlowProcess {
        try FlowProcess(
            key: Made.processKey(pid),
            path: .known(ObservedString(helperPath)),
            name: .known(ObservedString("web-helper")),
            signing: .known(Made.signing("com.example.web-helper")),
            parent: .unknown(.notReported),
            account: .known(.person)
        )
    }
}

/// What has places of a day, or could.
private enum PageName: CaseIterable {
    /// What every page is told, and what the Agents list keeps of it for the sessions' pages.
    case toldInputs, agentsInputs
    case activityLines, activityRows, activityInstrument, network, networkByProgram
    /// The list says how many places there are, and never which.
    case agents
    /// Each session's page, and its open row in Glance.
    case sessions, glance

    /// Whose places it says, of those whose places it may.
    func of(_ everyone: Set<Placed>) -> Set<Placed> {
        switch self {
        case .toldInputs, .activityLines, .activityRows, .activityInstrument, .network, .networkByProgram: everyone
        case .agents: []
        case .agentsInputs, .sessions, .glance: everyone.intersection(Placed.sessions)
        }
    }
}

/// A day in a real store by one source, and what the pages have of it.
private struct PlacedDay {
    let fixture: FlowStoreFixture
    private let source: ConnectionProviderID

    static let now = Made.time(600)

    /// Stores everyone's connections with their places, and that the day was read until now.
    init(by source: ConnectionProviderID) async throws {
        fixture = try await FlowStoreFixture.make()
        self.source = source
        let run = source == .sampling ? fixture.looks : fixture.exact
        for who in Placed.allCases {
            for (index, number) in who.numbers.enumerated() {
                var flow = try source == .sampling ? MadeFlow(number, who.attribution())
                    : .exact(number, who.attribution())
                flow.remote = .known(who.endpoint)
                flow.firstSeen = Double(10 * Int(number))
                flow.lastSeen = flow.firstSeen
                if source == .contentFilter {
                    flow.hostName = .known(ObservedHostName(name: ObservedString(who.host), source: .flow))
                }
                try await fixture.write((index == 0 ? flow.ended(at: 300) : flow).opened(run))
            }
        }
        try await fixture.store.write(FlowBatch(runs: [
            FlowRunProgress(
                run: fixture.looks, of: FlowStoreFixture.looksRun, readThrough: Self.now, latestLook: Self.now,
                ended: nil
            ),
            FlowRunProgress(
                run: fixture.exact, of: FlowStoreFixture.exactRun, readThrough: Self.now, latestLook: nil, ended: nil
            ),
        ]))
    }

    private var capabilities: ProviderCapabilities {
        source == .sampling ? .sampling : .contentFilter(watchOnly: true)
    }

    /// Opens the pages on it, by a list of browsers, while every session that the store has goes on.
    func open(by browsers: BrowserList) async throws -> OpenPages {
        let sessions = try await fixture.store.frame(ofDayFrom: Made.time(0)).sessions.sessions
        #expect(sessions.count == Placed.sessions.count)
        let days = (0 ..< 2).map { _ in
            StoredDays(
                store: fixture.store, sources: [capabilities], names: DayNames(agents: [], browsers: browsers)
            ) { _ in Made.time(0) }
        }
        return try OpenPages(
            days: days,
            told: ToldPage(days[0]),
            reader: AgentsReader(
                source: days[1].source(browsers: BrowserSessions()) {
                    ObserverState(.observing, since: nil, processesNotRead: .known(0))
                },
                running: RunningSessions(
                    SaidSessions(word: .running(sessions.map(\.session.root), at: Self.now)), personUserID: 501
                )
            )
        )
    }

    /// Whose places the store has.
    func stored() async throws -> Set<Placed> {
        try await Set(fixture.records().filter { !$0.facts.isFarEndNotKept }.compactMap {
            try Placed($0.facts.connection)
        })
    }

    /// Whose places each page is given, or says.
    func places(on page: OpenPages) async throws -> [PageName: Set<Placed>] {
        let inputs = page.told.inputs
        guard case let .watermark(mark) = try #require(inputs.last) else {
            Issue.record("What a page is told last is not a watermark.")
            return [:]
        }
        let words = PageWords(dayStart: Made.time(0), mark: mark, source: capabilities)
        let agents = try await AgentsPages(page.reader)
        let network = try words.network(inputs)
        var places = try [
            PageName.toldInputs: Self.given(inputs),
            .agentsInputs: Self.given(agents.reading.sessions.flatMap {
                agents.reading.ledger.inputs(of: $0.subject)
            } + agents.sessions.flatMap(\.inputs)),
            .activityLines: Self.said(words.lines(inputs, .glance)),
            // Of a connection with no name the row's cells say the address, and its line does not.
            .activityRows: Self.said(words.lines(inputs, .detail) + words.places(inputs)),
            .activityInstrument: Self.said(words.lines(inputs, .inspect)),
            .network: Self.said(network.rows + network.sentences.compactMap(\.self)),
            .networkByProgram: Self.said(words.programs(inputs).map(\.text)),
            .agents: Self.said(agents.list()),
        ]
        for (name, texts) in agents.pages() {
            places[name] = Self.said(texts)
        }
        #expect(places.count == PageName.allCases.count)
        return places
    }

    /// Whose places are in the inputs of a page, in any part of a connection.
    private static func given(_ inputs: [BurstGrouper.Input]) throws -> Set<Placed> {
        var places: Set<Placed> = []
        for case let .connection(record) in inputs {
            let isPlaced = record.remote.isKnown || record.firstContact.forActor.isKnown
                || record.firstContact.forMac.isKnown || record.destination.naming != .notKept
            if isPlaced, let who = try Placed(record.id) {
                places.insert(who)
            }
        }
        return places
    }

    private static func said(_ texts: [String]) -> Set<Placed> {
        Set(Placed.allCases.filter { who in texts.contains(where: who.isPlaced) })
    }
}

/// The pages that are open on a day: Activity and Network, which are told of it, and those of who runs, which read it
/// from the one keeper that the app has.
private struct OpenPages {
    /// The source of the first two, and that of the keeper.
    let days: [StoredDays]
    var told: ToldPage
    let reader: AgentsReader
}

private extension SessionSnapshot {
    /// The engine's word that these sessions run, and no others.
    static func running(_ roots: [SessionRoot], at moment: Date) throws -> SessionSnapshot {
        try SessionSnapshot(
            sessions: roots.map { root in
                try #require(SampleDaySession(root, .notKnown, project: nil, midnight: Made.time(0))).seen(at: moment)
            },
            changeCount: 1, latest: moment, observedThrough: moment, notObservedSince: nil, firstPassEnded: true,
            counts: SessionCounts()
        )
    }
}

/// The Agents list, each session's page and its open row in Glance, where every session of the day goes on.
private struct AgentsPages {
    let reading: AgentsReading
    let sessions: [AgentSessionReading]

    init(_ reader: AgentsReader) async throws {
        reading = try #require(await reader.reading(at: PlacedDay.now))
        var sessions: [AgentSessionReading] = []
        for session in reading.sessions.compactMap(\.subject.session) {
            try await sessions.append(#require(reader.reading(of: session, at: PlacedDay.now)))
        }
        self.sessions = sessions
    }

    /// The words of the list: its rows, and the apps under them.
    func list() -> [String] {
        let day = ListedDay(reading, at: PlacedDay.now)
        #expect(day.runs.count == Placed.sessions.count && day.today.actors.count == Placed.allCases.count)
        let runs = day.runs.flatMap { listed in
            [
                .agentName(listed.run, context: PageWords.context),
                .agentState(listed.run, now: day.now, context: PageWords.context),
                listed.totals.flatMap { Sentence.serviceTotals($0, context: PageWords.context) },
            ].compactMap(\.self)
        }
        let apps = day.today.actors.flatMap { actor in
            [Sentence.appName(actor, context: PageWords.context), .appDetail(actor, context: PageWords.context)]
        }
        return (runs + apps).map(\.text)
    }

    /// The words that name places, of the sessions' pages and of their open rows in Glance.
    func pages() -> [PageName: [String]] {
        var texts: [PageName: [String]] = [:]
        for page in sessions {
            let day = page.day(at: PlacedDay.now)
            let knowledge = page.knowledge(of: day)
            let rows = SessionFold(day, knowing: knowledge, context: PageWords.context).all.map { entry in
                SessionPlaceRow(entry, context: PageWords.context)
            }
            let top = TopPlaces(day, knowing: knowledge, treatedAsBrowser: nil, context: PageWords.context)
            texts[.sessions, default: []] += rows.map { Self.text($0.title, $0.detail) }
            texts[.glance, default: []] += top.rows.map { Self.text($0.title, $0.detail) + ($0.spoken ?? "") }
        }
        return texts
    }

    private static func text(_ title: DestinationRow.Line, _ detail: DestinationRow.Line?) -> String {
        [title.sentence.text, detail?.sentence.text ?? "-"].joined(separator: " | ")
    }
}
