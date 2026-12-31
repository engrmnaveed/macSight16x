// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// A day of looks on a Mac where agents run inside apps: two sessions of Claude Code, an app that Sight does not know
/// by its registry, one that has an agent of its own, and three others.
@MainActor
struct InsideDay {
    let xcode: Subject
    let cursor: Subject
    let claudeCode: ActorID
    let others: [Subject]

    init() throws {
        xcode = try Self.app("Xcode")
        cursor = try Self.app("Cursor", isRegistered: true)
        claudeCode = ActorID(rawValue: UUID())
        others = try ["Mail", "Zoom", "Slack"].map { try Self.app($0) }
    }

    static func entry(_ name: String) throws -> RegistryEntry {
        try #require(ActivityDemoTests.registry?.entries.first { $0.name.untrusted == name })
    }

    static func app(_ name: String, isRegistered: Bool = false) throws -> Subject {
        try Subject(
            id: ActorID(rawValue: UUID()), session: nil, kind: .app,
            name: isRegistered ? .registered(entry(name)) : .observed(ObservedString(name)),
            basis: Subject.Basis(
                strength: .observed, rule: isRegistered ? .codeSignature : nil, sessionRootRunning: nil
            )
        )
    }

    /// A session of Claude Code inside an app of the day, or of one that made no connection in it.
    func session(_ project: String, began: Date, in app: Subject?, named host: String) throws -> OngoingSession {
        try OngoingSession(
            subject: Subject(
                id: claudeCode, session: SessionID(rawValue: UUID()), kind: .agent,
                name: .registered(Self.entry("Claude Code")),
                basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(true))
            ),
            project: .named(ObservedString(project), parent: nil),
            host: .app(ObservedString(host)),
            hostApp: app?.id,
            start: .began(began),
            activity: AgentsDay.session(named: "Claude Code").activity
        )
    }

    /// The connections of a program to so many addresses, all gone but, where one is still open, the last.
    ///
    /// They were first seen so many seconds after ten, and gone so many after a minute past. Each program has a second
    /// of its own: a day is told in the order of the latest sightings, and those of one moment in the order of the
    /// connections' identifiers, which are new each time.
    static func connections(
        of subject: Subject, to addresses: ClosedRange<UInt8>, at second: Int = 0, isOpen: Bool = false
    ) throws -> [BurstGrouper.Input] {
        try addresses.map {
            try NetworkProgramsTests.connection(
                by: subject, to: NetworkProgramsTests.address($0), from: NetworkDay.at(10, 0, second),
                until: isOpen && $0 == addresses.upperBound ? nil : NetworkDay.at(10, 1, second)
            )
        }
    }

    /// The day with these sessions going on.
    static func day(_ sessions: [OngoingSession], _ inputs: [BurstGrouper.Input]) -> GivenDay {
        AgentsDay.given(inputs).with {
            $0.goingOn = SessionsGoingOn(all: sessions, at: AgentsDay.now)
            $0.countedSince = .unknown(.notCovered)
            $0.connections = .seen(
                ProviderCapabilities.sampling.coverage, areDecided: ProviderCapabilities.sampling.canEnforce
            )
        }
    }

    /// One session inside a terminal that made no connection, and one inside Xcode.
    func sessions() throws -> [OngoingSession] {
        try [
            session("acme-api", began: AgentsDay.at(9, 12), in: nil, named: "Terminal"),
            session("storefront-web", began: AgentsDay.at(8, 47), in: xcode, named: "Xcode"),
        ]
    }

    /// The whole day, with both sessions going on.
    func whole() throws -> GivenDay {
        let sessions = try sessions()
        return try Self.day(sessions, connections(sessions))
    }

    /// What the two sessions and the apps connected to.
    func connections(_ sessions: [OngoingSession]) throws -> [BurstGrouper.Input] {
        try Self.connections(of: sessions[0].subject, to: 1 ... 15, at: 0)
            + Self.connections(of: sessions[1].subject, to: 1 ... 5, at: 1)
            + Self.connections(of: xcode, to: 21 ... 21, at: 2)
            + Self.connections(of: cursor, to: 31 ... 32, at: 3, isOpen: true)
            + others.enumerated().flatMap { place, app in
                let address = UInt8(41 + place)
                return try Self.connections(of: app, to: address ... address, at: 4 + place, isOpen: place == 2)
            }
    }
}

/// The apps with an agent inside on the pages that the app makes (M2-41): a group in Agents, first in Glance's list of
/// what else is online, after the agents in Network, and no row among those who work.
@Suite(.hangCeiling)
@MainActor
struct AgentInsidePagesTests {
    /// A day with nothing said of what any session runs inside.
    static func unhosted(_ day: GivenDay) -> GivenDay {
        day.with { day in
            day.goingOn = SessionsGoingOn(all: day.reading.sessions.map {
                OngoingSession(subject: $0.subject, project: $0.project, start: $0.start, activity: $0.activity)
            }, at: AgentsDay.now)
        }
    }

    static func words(_ app: AgentsMarkedApps.App) -> [String] {
        [app.name.spoken, app.inside.spoken, app.detail.spoken]
    }

    // MARK: Agents

    /// The sample that the pictures are drawn of is what the app makes of such a day.
    @Test func `the marked apps are a group of their own, and the rest are the other apps`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page(InsideDay().whole().reading))
        let sample = AgentInsideSamples.list
        #expect(list.status == sample.status)
        #expect(list.agents.map { [$0.state, $0.project, $0.totals] }
            == sample.agents.map { [$0.state, $0.project, $0.totals] })
        let (marked, drawn) = try (#require(list.marked), #require(sample.marked))
        #expect(marked.apps.map(Self.words) == drawn.apps.map(Self.words))
        #expect(marked.apps.map(\.inside) == drawn.apps.map(\.inside) && marked.note == nil)
        let (others, drawnOthers) = try (#require(list.others.first), #require(sample.others.first))
        #expect(others.title == drawnOthers.title && others.summary == drawnOthers.summary)
        #expect(others.entries.map { [$0.name.spoken, $0.detail.spoken] }
            == drawnOthers.entries.map { [$0.name.spoken, $0.detail.spoken] })
        #expect(list.others.count == 1 && list.bots.isEmpty)
    }

    /// With none of them the row has the title it always had, and with nothing else there is no such row.
    @Test func `the heading goes by whether there is a marked app`() async throws {
        let day = try InsideDay()
        func list(_ apps: [Subject]) async throws -> AgentsList {
            let inputs = try apps.enumerated().flatMap { place, app in
                try InsideDay.connections(of: app, to: 1 ... 1, at: place)
            }
            return try await AgentsDay.list(AgentsDay.page(InsideDay.day([], inputs).reading))
        }
        let none = try await list(day.others)
        #expect(none.marked == nil && none.others.map(\.title) == ["Apps (at least 3)"])
        let one = try await list(day.others + [day.cursor])
        #expect(one.marked?.apps.map(\.name.spoken) == ["Cursor"])
        #expect(one.others.map(\.title) == ["Other apps (at least 3)"])
        let several = try await list([day.cursor, InsideDay.app("Visual Studio Code", isRegistered: true)])
        #expect(several.marked?.apps.map(\.name.spoken) == ["Cursor", "Visual Studio Code"])
        #expect(several.others.isEmpty)
        // The group stands in the list also where no agent is, and is not the Unavailable card's to hide.
        #expect(!several.isEmpty && several.agents.isEmpty)
    }

    /// The owner's decision of 30 December 2026. "Below" is true only where the card stands on the page, and the reason
    /// why an agent may run and not be listed is said over it as anywhere.
    @Test func `with no agent the first line says outside the apps below, where such apps are below`() async throws {
        let day = try InsideDay()
        func list(_ app: Subject, _ goingOn: (GivenDay) -> GivenDay = { $0 }) async throws -> AgentsList {
            let given = try InsideDay.day([], InsideDay.connections(of: app, to: 1 ... 1))
            return try await AgentsDay.list(AgentsDay.page(goingOn(given).reading))
        }
        let marked = try await list(day.cursor)
        #expect(marked.status == "No agents found outside the apps below." && marked.marked?.apps.count == 1)
        #expect(marked.footnote == "When you run one, it appears here by itself." && marked.agents.isEmpty)
        let plain = try await list(day.others[0])
        #expect(plain.status == "No agents found." && plain.marked == nil && plain.others.count == 1)
        #expect(plain.footnote == marked.footnote)
        let waiting = try await list(day.cursor) { $0.knowing(notStored: 1) }
        #expect(waiting.status == "An agent is running that isn't listed yet." && waiting.marked != nil)
    }

    /// Neither has that card, and neither says that no agent was found: that is the list's to say.
    @Test func `with no agent Glance and the Now page say nothing of agents over a marked app`() async throws {
        let app = try InsideDay().cursor
        let day = try InsideDay.day([], InsideDay.connections(of: app, to: 1 ... 1, isOpen: true))
        let glance = try await GlanceDay.list(GlanceDay.read(day).actors)
        #expect(glance.rows.isEmpty && glance.notice == nil)
        #expect(glance.online?.line == "At least 1 app is online.")
        #expect(glance.online?.programs.map(\.hasAgentInside) == [true])
        let stage = NowStage(isOfLooks: true, source: { NowStage.given(day) })
        await stage.connect(.connected)
        await stage.show()
        let now = try stage.day()
        #expect(now.actors.isEmpty && now.lines != nil && now.notice?.contains("agent") != true)
    }

    @Test func `the mark goes when the session is over, and the app keeps its number`() async throws {
        let day = try InsideDay()
        let whole = try day.whole()
        let wording = { (day: GivenDay) in
            let reading = day.reading
            return AgentsWording(
                source: AgentsSource(browsers: .sampleDay) { _ in reading },
                context: ActivityDemoTests.context
            )
        }
        let before = try #require(await wording(whole).read(
            at: AgentsDay.now, isOffline: false, identities: AgentsIdentities()
        ))
        let over = whole.with { $0.goingOn = SessionsGoingOn(all: [], at: AgentsDay.now) }
        let after = try #require(await wording(over).read(
            at: AgentsDay.now, isOffline: false, identities: before.identities
        ))
        let (first, second) = try (AgentsDay.list(before.page), AgentsDay.list(after.page))
        #expect(second.marked?.apps.map(\.name.spoken) == ["Cursor"])
        #expect(second.others.first?.title == "Other apps (at least 4)")
        let xcode = try #require(second.others.first?.entries.first { $0.name.spoken == "Xcode" })
        #expect(xcode.id == first.marked?.apps.first?.id)
    }

    @Test func `a browser with an agent inside has the browsers' line over it`() async throws {
        let day = try InsideDay()
        let session = try day.session("acme-api", began: AgentsDay.at(9, 12), in: day.xcode, named: "Xcode")
        let inputs = try [NetworkProgramsTests.connection(by: day.xcode, to: .ofBrowser)]
        let list = try await AgentsDay.list(AgentsDay.page(InsideDay.day([session], inputs).reading))
        #expect(list.marked?.note == "Sight doesn't keep what the apps on your list of browsers are connected to.")
        #expect(list.marked?.apps.map(\.detail.spoken) == ["At least 1 connection"] && list.others.isEmpty)
    }

    // MARK: Glance and the Now page

    @Test(arguments: [true, false])
    func `the Now page keeps Activity's distinction between an app and a program of the same name`(
        registered: Bool
    ) async throws {
        let app = try InsideDay.app("Cursor", isRegistered: registered)
        let feed = try NowActivityTests.feed(InsideDay.connections(of: app, to: 1 ... 1, isOpen: true))
        let activity = try await ActivitySampledDayTests.read(feed)
        let now = try await NowActivityTests.newest(feed, lastLook: AgentsDay.at(9, 59))
        let line = try #require(activity.lines.first)
        #expect(line.spoken.hasPrefix(registered ? "Cursor " : "A program named Cursor "))
        #expect(NowActivityTests.said(now.lines).map(\.words) == [line.spoken])
    }

    /// Those lists are for agents and bots. Who is counted, in the header and so in the meter's cell, is the same.
    @Test func `a marked app has no row among those who run, and comes first in what else is online`() async throws {
        let day = try InsideDay().whole()
        let (read, plain) = await (GlanceDay.read(day), GlanceDay.read(Self.unhosted(day)))
        let (list, unmarked) = try (GlanceDay.list(read.actors), GlanceDay.list(plain.actors))
        #expect(GlanceDay.names(list) == ["Claude Code", "Claude Code"])
        #expect(list.rows == unmarked.rows && list.more == nil && read.header == plain.header)
        let online = try #require(list.online)
        #expect(online.programs.map(\.name.spoken) == ["Cursor", "Slack"])
        #expect(online.programs.map(\.hasAgentInside) == [true, false])
        #expect(online.line == "At least 2 apps are also online." && online.line == unmarked.online?.line)
    }

    @Test func `the Now page and its lines are the same with a marked app and without`() async throws {
        let day = try InsideDay().whole()
        var pages: [NowDay] = []
        for day in [day, Self.unhosted(day)] {
            let stage = NowStage(isOfLooks: true, source: { NowStage.given(day) })
            await stage.connect(.connected)
            await stage.show()
            try pages.append(stage.day())
        }
        let (marked, plain) = (pages[0], pages[1])
        #expect(marked.actors.rows.map { AgentsDay.drawn($0.name) } == ["Claude Code", "Claude Code"])
        #expect(marked.actors.rows == plain.actors.rows)
        // As they are read, with whose mark each has: a line's number is its own feed's.
        let lines = NowActivityTests.said(marked.lines)
        #expect(!lines.isEmpty && lines == NowActivityTests.said(plain.lines))
        #expect(marked.lines?.entries.map(\.line?.actor) == plain.lines?.entries.map(\.line?.actor))
        #expect(!lines.contains { $0.words.contains("Agent inside") })
    }

    // MARK: Network

    /// What the session engine says of who runs, which a test changes.
    private actor Engine {
        var sessions: [OngoingSession]
        private(set) var asked = 0

        init(_ sessions: [OngoingSession]) {
            self.sessions = sessions
        }

        func say(_ sessions: [OngoingSession]) {
            self.sessions = sessions
        }

        func answer() -> AgentsInside {
            asked += 1
            return AgentsInside(sessions)
        }
    }

    private static func keeper(_ inputs: [BurstGrouper.Input], _ engine: Engine) -> LedgerKeeper {
        let given = LedgerInputs.onward(nil, mark: 1, inputs, coverage: .sampled)
        let source = DaySource.giving { position, moment in
            (position == nil ? given : .onward(position, mark: 1, [])).read(through: moment)
        }
        return LedgerKeeper(
            source: source, agentsInside: { _ in await engine.answer() }, context: ActivityDemoTests.context
        )
    }

    /// The rows of the page the next read makes.
    private static func rows(_ keeper: LedgerKeeper) async throws -> [NetworkProgramRow] {
        let read = try await LedgerKeeperTests.read(keeper)
        return try NetworkDay.programs(read.page).rows
    }

    @Test func `by program the marked apps stand after the agents, and one with its own agent says so`() async throws {
        let day = try InsideDay()
        let sessions = try day.sessions()
        let engine = Engine(sessions)
        let keeper = try Self.keeper(day.connections(sessions), engine)
        let marked = try await Self.rows(keeper)
        #expect(marked.map(\.name.spoken) == ["Claude Code", "Cursor", "Xcode", "Mail", "Zoom", "Slack"])
        #expect(marked.map(\.hasAgentInside) == [false, true, true, false, false, false])
        #expect(marked.map(\.actor) == [.agent, .other, .other, .other, .other, .other])
        #expect(marked.map(\.notes) == [
            [], ["This may include what Cursor's own agent connected to."], [], [], [], [],
        ])
        // The page made again from what is held asks nobody.
        let again = try #require(await keeper.page(isOpen: true))
        #expect(try NetworkDay.programs(again.page).rows == marked)
        #expect(await engine.asked == 1 && again.worded == 0)

        // The session is over: at the next read, with nothing new in the day, the app is one of the rest.
        await engine.say([])
        let after = try await Self.rows(keeper)
        #expect(after.map(\.hasAgentInside) == [false, true, false, false, false, false])
        let (was, now) = try (#require(marked.dropFirst(2).first), #require(after.first { $0.name.spoken == "Xcode" }))
        #expect(was.id == now.id && was.lines == now.lines && was.title == now.title)
    }

    /// The feed as the app makes it, with who runs and with nobody to ask. It is read by its keeper: the feed's own
    /// read has the app's limit, and no test depends on how long a read takes.
    @Test(arguments: [true, false])
    func `a feed asks who it was given, and keeps none of the answer once the day begins again`(
        isGiven: Bool
    ) async throws {
        let day = try InsideDay()
        let sessions = try day.sessions()
        let goingOn = SessionsGoingOn(all: sessions, at: AgentsDay.now)
        let running = RunningSessions { _ in goingOn }
        let given = try LedgerInputs.onward(nil, mark: 1, day.connections(sessions), coverage: .sampled)
        let feed = NetworkFeed(
            source: .giving { given.read(through: $1) }, running: isGiven ? running : nil,
            context: ActivityDemoTests.context, refresh: .everyMinute, now: { NetworkDay.now }
        )
        let keeper = try #require(feed.keeper)
        let marked = try await Self.rows(keeper).filter(\.hasAgentInside)
        #expect(marked.map(\.name.spoken) == (isGiven ? ["Cursor", "Xcode"] : ["Cursor"]))
        #expect(await !keeper.keepsNothing)
        await keeper.begin(1)
        #expect(await keeper.keepsNothing)
    }

    /// The engine is asked with the day in hand. A read that waited while the next day was told would else give a page
    /// of that day, with what the engine said of the one before.
    @Test func `a page whose day began again while the engine was asked is never made`() async throws {
        let day = try InsideDay()
        let given = try LedgerInputs.onward(
            nil, mark: 1, InsideDay.connections(of: day.cursor, to: 1 ... 1), coverage: .sampled
        )
        let gate = Gate()
        let keeper = LedgerKeeper(
            source: .giving { given.read(through: $1) },
            agentsInside: { _ in
                await gate.pass()
                return .none
            },
            context: ActivityDemoTests.context
        )
        let before = Task { await keeper.read(at: NetworkDay.now) }
        await gate.waitForArrivals(1)
        let next = Task { await keeper.read(at: NetworkDay.now, of: 1) }
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        #expect(await before.value == nil)
        await gate.letOneThrough()
        #expect(try await NetworkDay.programs(#require(next.value).page).rows.map(\.name.spoken) == ["Cursor"])
    }
}
