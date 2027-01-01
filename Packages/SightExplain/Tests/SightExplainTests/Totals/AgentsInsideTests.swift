// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the tests of the mark "Agent inside" build from.
enum Inside {
    /// An app that the registry names, as a page has it once it is known by who signed it.
    static func registered(_ name: String, account: Subject.Account = .person) throws -> Subject {
        try Subject(
            id: ActorID(),
            session: nil,
            kind: .app,
            name: .registered(BundledRegistry.entry(named: name)),
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: nil),
            account: account
        )
    }

    /// A session going on of an agent, begun at a moment, inside an app or inside none.
    static func session(
        _ agent: Subject, in app: Subject?, began: Double = 0, host: AgentRun.Host? = nil
    ) -> OngoingSession {
        OngoingSession(
            subject: agent,
            project: .none,
            host: host ?? app.map { .app(named: $0.name) } ?? .notKnown,
            hostApp: app?.id,
            start: .began(Clock.at(began)),
            activity: SessionActivity(covering: [.process])
        )
    }

    /// The day of these programs, each with one connection open now, with these sessions going on in it. They were
    /// last seen in the order given, within the second before now, so that no two tie.
    static func today(_ subjects: [Subject], _ sessions: [OngoingSession] = []) throws -> ActorsToday {
        let address = try LedgerWords.address(1)
        var ledger = ActorsLedger(dayStart: Clock.start, treatedAsBrowsers: [])
        let inputs = try subjects.enumerated().map { place, subject in
            try Record(subject, address).open(at: 99 + Double(place) / 100).input
        }
        ledger.apply(inputs + [Marks.watermark(100)])
        return ActorsToday(
            ledger, connections: AgentsReading.knowsAll, at: Clock.at(100), agentsInside: AgentsInside(sessions)
        )
    }
}

/// Which apps have the mark, and that it changes nothing else of a day (M2-41).
struct AgentsInsideTests {
    // MARK: Which apps

    @Test func `an app has the mark while a session runs inside it, whether or not Sight knows the app`() throws {
        let (known, unknown) = try (Inside.registered("Claude"), Subjects.observed("app-a"))
        let agent = try Subjects.registered("Claude Code")
        for app in [known, unknown] {
            let inside = AgentsInside([Inside.session(agent, in: app)])
            #expect(inside.mark(of: app) == AgentsInside.Mark(running: [agent], hasOwn: false))
            #expect(AgentsInside([Inside.session(agent, in: nil)]).mark(of: app) == nil)
            #expect(AgentsInside.none.mark(of: app) == nil)
        }
        #expect(try AgentsInside([Inside.session(agent, in: known)]).mark(of: Subjects.observed("app-b")) == nil)
    }

    @Test func `only matching hosts count towards a registered row and its order of agents`() throws {
        let app = try Inside.registered("Claude")
        let first = try Subjects.registered("Claude Code")
        let second = try Subjects.registered("Codex")
        let other = try Inside.registered("Cursor")
        let mismatches = [
            Inside.session(first, in: app, host: .app(ObservedString("Claude"))),
            Inside.session(second, in: app, host: .app(named: other.name)),
        ]
        #expect(AgentsInside(mismatches).mark(of: app) == nil)
        let matching = [
            Inside.session(second, in: app, began: 10), Inside.session(first, in: app, began: 20),
            Inside.session(second, in: app, began: 30),
        ]
        #expect(AgentsInside(mismatches + matching).mark(of: app)?.running == [second, first])
    }

    /// The registry says which these are, and a name that only reads like one's does not.
    @Test func `an app with an agent of its own has the mark by itself`() throws {
        for (name, isMarked) in [
            ("Cursor", true), ("Visual Studio Code", true), ("Claude", false), ("ChatGPT", false), ("Ollama", false),
        ] {
            let app = try Inside.registered(name)
            let own = AgentsInside.Mark(running: [], hasOwn: true)
            #expect(AgentsInside.none.mark(of: app) == (isMarked ? own : nil), "\(name)")
        }
        #expect(try AgentsInside.none.mark(of: Subjects.observed("Cursor")) == nil)
        let (cursor, agent) = try (Inside.registered("Cursor"), Subjects.registered("Claude Code"))
        #expect(AgentsInside([Inside.session(agent, in: cursor)]).mark(of: cursor)
            == AgentsInside.Mark(running: [agent], hasOwn: true))
    }

    @Test func `nothing but an app of the person's has the mark`() throws {
        let agent = try Subjects.registered("Claude Code")
        for subject in try [
            Subjects.registered("Cursor"), Subjects.bot("bot-a"), Subjects.system(), Subjects.notKnown(),
            Subjects.observed("tool-a", kind: .program), Agents.possible("aider"),
            Inside.registered("Cursor", account: .another),
        ] {
            #expect(AgentsInside([Inside.session(agent, in: subject)]).mark(of: subject) == nil)
        }
    }

    @Test func `each agent is told once, the one that began first before the others`() throws {
        let app = try Subjects.observed("app-a")
        let (claude, codex) = try (Subjects.registered("Claude Code"), Subjects.registered("Codex"))
        let again = try Actors.agent(claude.id, session: SessionID())
        let sessions = [
            Inside.session(claude, in: app, began: 20), Inside.session(codex, in: app, began: 10),
            Inside.session(again, in: app, began: 30),
        ]
        for sessions in [sessions, sessions.reversed()] {
            #expect(AgentsInside(sessions).mark(of: app)?.running == [codex, claude])
        }
    }

    // MARK: What it changes

    /// Every figure of every actor is what it was, and so are its kind and whose each connection is. The apps are in
    /// two lists in the place of one.
    @Test func `the mark moves an app and changes no figure of the day`() throws {
        let (cursor, mail, notes) = try (Inside.registered("Cursor"), Actors.app("Mail"), Actors.app("Notes"))
        let agent = try Subjects.registered("Claude Code")
        let subjects = try [agent, notes, cursor, mail, Subjects.system(), Actors.otherAccount()]
        let day = try Inside.today(subjects, [Inside.session(agent, in: mail)])
        let plain = try Inside.today(subjects)
        #expect(day.actors.map(\.subject) == plain.actors.map(\.subject))
        #expect(day.actors.map(\.connections) == plain.actors.map(\.connections))
        #expect(day.actors.map(\.totals) == plain.actors.map(\.totals) && day.macOS == plain.macOS)
        #expect(day.apps.map(\.subject) == plain.apps.map(\.subject))
        #expect(day.apps.map(\.subject.shownKind) == [.app, .app, .app])

        #expect(day.markedApps.map(\.subject) == [cursor, mail])
        #expect(day.appsRow.map(\.subject).first == notes && day.appsRow.count == 2)
        // The row's title and its line are of the rows under it.
        #expect(day.appsSummary?.apps.exact == 2 && plain.appsSummary?.apps.exact == 3)
        #expect(plain.markedApps.map(\.subject) == [cursor])
    }

    @Test func `it prints nothing of what it holds`() throws {
        let app = try Subjects.observed("app-a")
        let inside = try AgentsInside([Inside.session(Subjects.registered("Codex"), in: app)])
        let mark = try #require(inside.mark(of: app))
        #expect(String(describing: inside) == AgentsInside.placeholder && Mirror(reflecting: inside).children.isEmpty)
        #expect(String(describing: mark) == AgentsInside.Mark.placeholder)
        #expect(Mirror(reflecting: mark).children.isEmpty)
    }
}
