// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// Which apps of a stored day have an agent inside, by what the session engine says of who runs in them (M2-41).
@Suite(.timeLimit(.minutes(20)))
struct AgentsInsideDayTests {
    static let mail = MadeDay.Maker.mailPath

    /// The names of the apps with the mark, as a page that lists who runs has them.
    static func marked(_ reader: AgentsReader, at moment: Double = 100) async throws -> [String] {
        let day = try await ListedDay(reader.read(at: moment), at: Clock.at(moment))
        return day.today.markedApps.map { Sentence.appName($0, context: AgentsWords.context).reading(.styled).text }
    }

    /// A day in which an app connected, and one session of an agent, which runs inside what its engine says.
    static func kept(inside host: HostApp, hasExited: Bool = false) throws -> KeptDay {
        var day = try KeptDay.day([5])
        let run = try #require(day.runs.keys.first)
        try day.add(50, by: .mail(webView: false), to: .address(50), in: run, at: 20)
        return try KeptDay(day, word(inside: host, hasExited: hasExited))
    }

    static func word(
        inside host: HostApp, hasExited: Bool = false, life: SessionLife = .running(heldOpenBy: .root)
    ) throws -> SessionSnapshot {
        var session = try SessionsGoingOnTests.session(5, life: life, host: host)
        session.hostHasExited = hasExited
        return SessionsGoingOnTests.snapshot([session])
    }

    /// Whether or not Sight knows the app, and only while both the session and the app run.
    @Test func `an app has the mark while an agent runs in it, until either of the two is over`() async throws {
        let inMail = SessionsGoingOnTests.app(Self.mail)
        let kept = try Self.kept(inside: inMail)
        #expect(try await Self.marked(kept.reader) == ["Example Mail"])
        try await kept.engine.say(Self.word(inside: inMail, hasExited: true))
        #expect(try await Self.marked(kept.reader).isEmpty, "the app has quit")
        try await kept.engine.say(Self.word(inside: inMail))
        #expect(try await Self.marked(kept.reader) == ["Example Mail"])
        try await kept.engine.say(Self.word(inside: inMail, life: .ended(stillRunning: 0)))
        #expect(try await Self.marked(kept.reader).isEmpty, "the session is over")
    }

    /// It is told by where the app's bundle is, byte for byte.
    @Test(arguments: [
        SessionsGoingOnTests.app("/Applications/Example Other.app"),
        SessionsGoingOnTests.app("/Applications/example mail.app"),
        SessionsGoingOnTests.app("/Volumes/Copy/Example Mail.app"),
        .program(SessionsGoingOnTests.process(mail + "/Contents/MacOS/Example Mail")),
        .launchd, .notKnown(.parentGone),
    ])
    func `an agent that runs inside something else marks no app`(host: HostApp) async throws {
        #expect(try await Self.marked(Self.kept(inside: host).reader).isEmpty)
    }

    /// Network has the day of another reader, and asks the same engine.
    @Test func `the reading of the day that Network has gives the same apps`() async throws {
        let kept = try Self.kept(inside: SessionsGoingOnTests.app(Self.mail))
        var page = DayPage(over: kept.store)
        let telling = try await page.read(at: 100)
        let running = RunningSessions(kept.engine, personUserID: MadeMac.person)
        let inside = await running.agentsInside(in: telling.sessions)
        let programs = LedgerByProgram(page.ledger(at: 100), agentsInside: inside).programs
        #expect(programs.map { $0.inside != nil } == [false, true, false])
        #expect(programs.map(\.user.subject.kind) == [.agent, .app, .program])
        #expect(await RunningSessions(nil, personUserID: MadeMac.person).agentsInside(in: telling.sessions) == .none)
    }

    /// The day is told in parts and goes on from read to read, and an app stays known by a connection of any of them.
    @Test func `an app that connected in an earlier part of the day is still told`() async throws {
        let host = SessionsGoingOnTests.app(Self.mail)
        let kept = try Self.kept(inside: .launchd)
        #expect(try await Self.marked(kept.reader).isEmpty)
        try await kept.store.change { day in
            let run = try #require(day.runs.keys.first)
            try day.add(60, to: .address(60), in: run, at: 130)
            try day.read(run, through: 200)
        }
        try await kept.engine.say(Self.word(inside: host))
        #expect(try await Self.marked(kept.reader, at: 200) == ["Example Mail"])
        let small = KeptDay.reader(kept.store, kept.engine, partSize: 1)
        #expect(try await Self.marked(small, at: 200) == ["Example Mail"])
    }

    /// By the engine itself, from the processes of a Mac.
    @Test func `a terminal has the mark for as long as it and its agent run`() async throws {
        var mac = try MadeMac()
        let path = Self.mail + "/Contents/MacOS/Example Mail"
        let first = mac.start(mac.key(200), path, at: 0)
        let agent = mac.start(mac.key(300, started: 1), MadeMac.agentPath, of: first, at: 0)
        mac.open()
        var day = try KeptDay.day([])
        let run = try #require(day.runs.keys.first)
        try day.add(50, by: .mail(webView: false), to: .address(50), in: run, at: 20)
        day.sessions = try [MadeDay.row(of: mac.root(agent), id: KeptDay.id(1))]
        let kept = KeptDay(day, mac.snapshot)
        #expect(try await Self.marked(kept.reader) == ["Example Mail"])
        var agentGone = mac
        agentGone.exit(agent, at: 60)
        await kept.engine.say(agentGone.snapshot)
        #expect(try await Self.marked(kept.reader).isEmpty)
        mac.exit(first, at: 60)
        await kept.engine.say(mac.snapshot)
        #expect(try await Self.marked(kept.reader).isEmpty)
    }
}
