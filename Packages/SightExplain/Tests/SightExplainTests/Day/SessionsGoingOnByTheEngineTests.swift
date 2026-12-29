// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// The sessions going on by what the session engine itself says of a Mac. `SessionsGoingOnTests` makes its word up.
@Suite(.timeLimit(.minutes(20)))
struct SessionsGoingOnByTheEngineTests {
    /// A page of a day that was read through a moment, with these sessions in its store.
    private static func page(
        _ rows: [FlowSessionRecord] = [],
        through: Double = 100,
        streamOffset: Double = 0,
        names: DayNames = .made
    ) throws -> DayPage {
        var day = MadeDay()
        try day.read(day.open(at: 0, streamOffset: streamOffset), through: through)
        day.sessions = rows
        return DayPage(over: DayStore(day), names: names)
    }

    private static func telling(_ rows: [FlowSessionRecord] = [], through: Double = 100) async throws -> DayTelling {
        var page = try page(rows, through: through)
        return try await page.read(at: through)
    }

    private static func id(_ number: UInt8) -> SessionID {
        SessionID(rawValue: MadeDay.uuid(of: [9, number]))
    }

    // MARK: - None is said, and only then

    /// On most Macs no agent runs for hours at a time. Nothing is told of the sessions then, but that Sight looked.
    @Test func `none runs where none was found, and not before the first look`() async throws {
        let telling = try await Self.telling(through: 40000)
        var mac = try MadeMac()
        mac.start(mac.key(100), at: 0)
        let before = telling.sessionsGoingOn(in: mac.snapshot)
        #expect(before.sessions == .unknown(.notReported) && !before.isNone)
        mac.open()
        #expect(!telling.sessionsGoingOn(in: mac.snapshot).isNone)
        mac.endFirstPass(at: 5)
        #expect(telling.sessionsGoingOn(in: mac.snapshot).isNone)
        mac.pass(hours: 1 ... 9)
        #expect(telling.sessionsGoingOn(in: mac.snapshot).isNone)

        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 36000)
        let running = telling.sessionsGoingOn(in: mac.snapshot)
        #expect(running.sessions == .known([]) && running.notStored == 1 && !running.isNone)
        mac.exit(agent, at: 36060)
        #expect(telling.sessionsGoingOn(in: mac.snapshot).isNone)
        #expect(!telling.sessionsGoingOn(in: nil).isNone)
    }

    /// An agent is known by the signature of its program. Each look asks for a few, and a start has those of the whole
    /// Mac to ask for, so an agent that ran before Sight did may not be known for minutes.
    ///
    /// So none is said once the provider has asked for the signatures of all that ran at its start, and not before.
    @Test(arguments: [false, true])
    func `none is not said while an agent that ran before Sight may still be unknown`(isAgent: Bool) async throws {
        let telling = try await Self.telling()
        var mac = try MadeMac()
        mac.readsSignatures = false
        let program = mac.start(mac.key(300), isAgent ? MadeMac.agentPath : "/usr/bin/example", at: 0)
        mac.open()
        let early = telling.sessionsGoingOn(in: mac.snapshot)
        #expect(early.sessions == .known([]) && early.notStored == 0 && !early.isNone)
        mac.sign(program, at: 60)
        #expect(!telling.sessionsGoingOn(in: mac.snapshot).isNone)
        let before = mac.snapshot.changeCount
        mac.endFirstPass(at: 60)
        let known = telling.sessionsGoingOn(in: mac.snapshot)
        #expect(known.isNone == !isAgent && known.notStored == (isAgent ? 1 : 0))
        #expect(mac.snapshot.changeCount > before, "what a page can tell it by: no session changed")
    }

    /// The person's own agents were all looked for, and another's still runs.
    @Test func `with the first pass over, another login's agent still keeps none from being said`() async throws {
        let telling = try await Self.telling()
        var mac = try MadeMac()
        let theirs = mac.start(mac.key(300), MadeMac.agentPath, owner: MadeMac.another, at: 0)
        mac.open()
        mac.endFirstPass(at: 5)
        let beside = telling.sessionsGoingOn(in: mac.snapshot)
        #expect(beside.firstPassEnded && beside.inOtherAccounts == 1 && !beside.isNone)
        mac.exit(theirs, at: 60)
        #expect(telling.sessionsGoingOn(in: mac.snapshot).isNone)
    }

    /// Whether it runs unattended is asked of now, not of the last time that anything changed.
    @Test(arguments: [(hours: 20, isLong: false), (30, true), (200, true)])
    func `an agent that is quiet for more than a day was seen alive for that long`(
        hours: Int, isLong: Bool
    ) async throws {
        var mac = try MadeMac()
        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 0)
        mac.open()
        mac.pass(hours: 1 ... hours)
        let row = try MadeDay.row(of: mac.root(agent), id: Self.id(1))
        let going = try await Self.telling([row], through: Double(hours * 3600 + 5)).sessionsGoingOn(in: mac.snapshot)
        #expect(try #require(going.named?.first).unattended?.aliveForMoreThanADay == isLong)
    }

    // MARK: - Whose it is

    /// The provider sees every account's processes, so the engine finds their agents too. Of those in another login a
    /// page has the number alone, and one that runs as root is told as the person's.
    @Test func `an agent of another account is not told as the person's`() async throws {
        var mac = try MadeMac()
        let theirs = mac.start(mac.key(300), MadeMac.agentPath, owner: MadeMac.another, at: 0)
        mac.open()
        let row = try MadeDay.row(of: mac.root(theirs), id: Self.id(1))
        for rows in [[], [row]] {
            let alone = try await Self.telling(rows).sessionsGoingOn(in: mac.snapshot)
            #expect(alone.sessions == .known([]) && alone.notStored == 0 && alone.inOtherAccounts == 1)
            #expect(!alone.isNone)
        }

        let own = mac.start(mac.key(310), MadeMac.agentPath, at: 40)
        let asRoot = mac.start(mac.key(320), MadeMac.agentPath, owner: 0, at: 40)
        let rows = try [
            row, MadeDay.row(of: mac.root(own), id: Self.id(2)), MadeDay.row(of: mac.root(asRoot), id: Self.id(3)),
        ]
        let beside = try await Self.telling(rows).sessionsGoingOn(in: mac.snapshot)
        #expect(Set(beside.named?.map(\.subject.session) ?? []) == [Self.id(2), Self.id(3)])
        #expect(beside.notStored == 0 && beside.inOtherAccounts == 1)
        mac.exit(theirs, at: 60)
        #expect(try await Self.telling(rows).sessionsGoingOn(in: mac.snapshot).inOtherAccounts == 0)
    }

    // MARK: - The join

    /// A process number comes again once its process has exited. The session is another one then, and has the row of
    /// its own, or none yet.
    @Test func `a number used again does not bring the row of the one before`() async throws {
        var mac = try MadeMac()
        let first = mac.start(mac.key(300, started: 10), MadeMac.agentPath, at: 0)
        mac.open()
        mac.exit(first, at: 20)
        let second = mac.start(mac.key(300, started: 30), MadeMac.agentPath, at: 40)
        let old = try MadeDay.row(of: mac.root(first), id: Self.id(1), ended: 20)
        let new = try MadeDay.row(of: mac.root(second), id: Self.id(2), firstSeen: 40)
        let both = try await Self.telling([old, new]).sessionsGoingOn(in: mac.snapshot)
        #expect(both.named?.map(\.subject.session) == [Self.id(2)] && both.notStored == 0)
        let early = try await Self.telling([old]).sessionsGoingOn(in: mac.snapshot)
        #expect(early.sessions == .known([]) && early.notStored == 1)
    }

    /// A start of Sight ends in the store what it did not find at once. When the engine finds it after all, it goes on,
    /// and the row that has an end is still its own.
    @Test func `one that goes on is told, though its row has an end`() async throws {
        var mac = try MadeMac()
        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 60)
        mac.open()
        let row = try MadeDay.row(of: mac.root(agent), id: Self.id(1), firstSeen: -500, ended: 50)
        let going = try await Self.telling([row]).sessionsGoingOn(in: mac.snapshot)
        #expect(going.named?.map(\.subject.session) == [Self.id(1)] && going.notStored == 0)
        #expect(going.named?.first?.start == .seenSince(Clock.at(-500)))
    }

    /// Two of one agent in one folder are told apart by where they were started, and each is told by its own rule.
    @Test func `two of one agent have what tells them apart`() async throws {
        var mac = try MadeMac()
        let terminal = mac.start(mac.key(200), MadeMac.terminalPath + "/Contents/MacOS/terminal", at: 0)
        let one = mac.start(mac.key(300, started: 1), MadeMac.agentPath, at: 0)
        let other = mac.start(mac.key(310, started: 1), MadeMac.agentPath, of: terminal, at: 0)
        mac.open()
        let rows = try [
            MadeDay.row(of: mac.root(one), id: Self.id(1)), MadeDay.row(of: mac.root(other), id: Self.id(2)),
        ]
        var page = try Self.page(rows, names: .made(agents: [mac.entry]))
        let sessions = try #require(await page.read(at: 100).sessionsGoingOn(in: mac.snapshot).named)
            .sorted { $0.tellApart?.root.process.pid ?? 0 < $1.tellApart?.root.process.pid ?? 0 }
        #expect(sessions.map(\.tellApart?.root) == [mac.root(one), mac.root(other)])
        #expect(sessions.map(\.tellApart?.project?.name) == ["acme-api", "acme-api"])
        #expect(sessions.map(\.tellApart?.host.appName?.untrusted) == [nil, "Example Terminal"])
        #expect(sessions.first?.tellApart?.host == .launchd)
        #expect(sessions.map(\.subject.name) == [.registered(mac.entry), .registered(mac.entry)])
        #expect(sessions.map(\.subject.basis.rule) == [.codeSignature, .codeSignature])
    }

    /// An agent runs inside its terminal for as long as the terminal runs, and one that the system started inside
    /// nothing.
    @Test func `an agent runs inside its terminal until that has quit`() async throws {
        var mac = try MadeMac()
        let terminal = mac.start(mac.key(200), MadeMac.terminalPath + "/Contents/MacOS/terminal", at: 0)
        let inside = mac.start(mac.key(300, started: 1), MadeMac.agentPath, of: terminal, at: 0)
        let alone = mac.start(mac.key(310, started: 1), MadeMac.agentPath, at: 0)
        mac.open()
        let rows = try [
            MadeDay.row(of: mac.root(inside), id: Self.id(1)), MadeDay.row(of: mac.root(alone), id: Self.id(2)),
        ]
        var page = try Self.page(rows)
        let telling = try await page.read(at: 100)
        let today = page.actors(at: 100)
        // What each is inside of, as the list's row and the session's page have it.
        func hosts() throws -> [SessionID?: AgentRun.Host] {
            let sessions = try #require(telling.sessionsGoingOn(in: mac.snapshot).named)
            return try Dictionary(uniqueKeysWithValues: sessions.map { session in
                let run = try session.run(
                    today: today, at: #require(today.watermark), countedSince: .unknown(.notCovered)
                )
                #expect(run.host == session.host)
                return (session.subject.session, run.host)
            })
        }
        #expect(try hosts() == [Self.id(1): .app(ObservedString("Example Terminal")), Self.id(2): .none])
        mac.exit(terminal, at: 60)
        #expect(try hosts() == [Self.id(1): .none, Self.id(2): .none])
    }

    /// What the app's own keeper of the day gives of all this, read by read (`AgentsReader`).
    @Test func `the pages' keeper follows the engine from no pass to an agent that is listed`() async throws {
        var mac = try MadeMac()
        mac.start(mac.key(100), at: 0)
        var day = MadeDay()
        try day.read(day.open(at: 0), through: 200)
        let kept = KeptDay(day, mac.snapshot)
        #expect(try await kept.reader.read(at: 200).goingOn.sessions == .unknown(.notReported))
        mac.open()
        await kept.engine.say(mac.snapshot)
        #expect(try await !kept.reader.read(at: 200).goingOn.isNone)
        mac.endFirstPass(at: 5)
        await kept.engine.say(mac.snapshot)
        #expect(try await kept.reader.read(at: 200).goingOn.isNone)

        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 190)
        await kept.engine.say(mac.snapshot)
        let started = try await kept.reader.read(at: 200)
        #expect(started.sessions.isEmpty && started.goingOn.notStored == 1)
        try await kept.store.change { [root = mac.root(agent)] day in
            day.sessions = try [MadeDay.row(of: root, id: Self.id(1), firstSeen: 190)]
        }
        #expect(try await kept.reader.read(at: 205).listed == [Self.id(1)])
        mac.exit(agent, at: 210)
        await kept.engine.say(mac.snapshot)
        #expect(try await kept.reader.read(at: 215).goingOn.isNone)
    }

    // MARK: - Working

    /// The first of two late looks found a program of the agent, which may have started at any time of the gap, and the
    /// second found nothing. The engine's moment and the store's gap come by two offsets, read one after the other, so
    /// they are seldom the same number.
    @Test(arguments: [(0.0, 0.0), (0.25, 0), (0.000_31, 0.000_004), (3600.7, -0.02), (-40.1, 0.2)])
    func `what the look at a gap's end found is not work, by whatever clocks`(
        offset: Double, slip: Double
    ) async throws {
        var mac = try MadeMac(offset: offset)
        let agent = mac.start(mac.key(300), MadeMac.agentPath, at: 0)
        mac.open()
        let end = 130.123_456_7
        try mac.gap(10, end)
        mac.start(mac.key(301), of: agent, at: end)
        try mac.gap(200, 230)
        var day = MadeDay()
        try day.read(day.open(at: 0, streamOffset: offset), through: 240)
        try day.gap(10, end + slip, in: [.processes])
        try day.gap(200, 230 + slip, in: [.processes])
        day.sessions = try [MadeDay.row(of: mac.root(agent), id: Self.id(1))]
        var page = DayPage(over: DayStore(day))
        let going = try await page.read(at: 241).sessionsGoingOn(in: mac.snapshot)
        let session = try #require(going.named?.first)
        #expect(session.activity.latest(.process).isKnown)
        let today = page.actors(at: 241)
        let run = try session.run(today: today, at: #require(today.watermark), countedSince: .unknown(.notCovered))
        #expect(run.activity == .notCovered)
    }
}
