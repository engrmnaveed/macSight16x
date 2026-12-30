// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

extension SessionsGoingOn {
    /// The sessions, or `nil` where they are not known.
    var named: [OngoingSession]? {
        guard case let .known(sessions) = sessions else { return nil }
        return sessions
    }
}

/// The sessions going on: the engine's, under the identifiers of the store. The engine's word is made up here, and is
/// its own in `SessionsGoingOnByTheEngineTests`.
@Suite(.timeLimit(.minutes(20)))
struct SessionsGoingOnTests {
    /// How far the engine's clock is behind the store's in these tests.
    static let offset = 40.0

    static func root(_ pid: Int32) -> SessionRoot {
        SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_760_000_000_000),
            agent: AgentKey(rawValue: "example-agent"),
            rule: .codeSignature
        )
    }

    /// The engine's word on a session, first seen at a moment of its own clock.
    static func session(
        _ pid: Int32,
        firstSeen: Double = 0,
        in folder: String? = nil,
        life: SessionLife = .running(heldOpenBy: .root),
        agent: SessionAgentFacts? = nil,
        host: HostApp = .launchd
    ) throws -> AgentSession {
        let rule = try #require(ProjectRule(home: "/Users/example"))
        let digest = try #require(RegistryDigest(bytes: Array(repeating: 1, count: 32)))
        var project = SessionProject()
        if let folder {
            project.observe(.known(ObservedString(folder)), rule: rule)
        }
        return AgentSession(
            root: root(pid),
            agent: agent,
            registry: RegistryIdentity(sequence: 1, digest: digest),
            rootProgram: .notKnown,
            chain: .none,
            replaced: nil,
            rootNowIn: nil,
            strength: .observed,
            firstSeen: Clock.at(firstSeen - offset),
            firstSeenIsStart: false,
            host: host,
            project: project,
            projectID: nil,
            life: life,
            end: nil,
            activity: SessionActivity(covering: [.process]),
            counts: AgentSession.Counts(),
            gaps: AgentSession.Gaps()
        )
    }

    /// What the engine says after a look, its first pass over by then. No session has changed for a while, and with
    /// none nothing was ever told.
    static func snapshot(
        _ sessions: [AgentSession],
        observedThrough: Date? = Clock.at(100 - offset),
        notObservedSince: Date? = nil,
        firstPassEnded: Bool = true
    ) -> SessionSnapshot {
        SessionSnapshot(
            sessions: sessions,
            changeCount: sessions.count,
            latest: sessions.isEmpty ? nil : Clock.at(0 - offset),
            observedThrough: observedThrough,
            notObservedSince: notObservedSince,
            firstPassEnded: firstPassEnded,
            counts: SessionCounts()
        )
    }

    static func id(_ pid: Int32) -> SessionID {
        SessionID(rawValue: MadeDay.uuid(of: [UInt8(pid)]))
    }

    static func row(
        _ pid: Int32,
        firstSeen: Double = 0,
        isStart: Bool = false,
        signing: FlowFact<SigningIdentity> = .unknown(.notReported),
        ended: Double? = nil
    ) throws -> FlowSessionRecord {
        try MadeDay.row(
            of: root(pid), id: id(pid), firstSeen: firstSeen, isStart: isStart, signing: signing, ended: ended
        )
    }

    /// A day whose store has some sessions, as it is told on a Mac whose clock may be ahead of the store's. The run of
    /// an earlier start of Sight is over, and its stream had another clock.
    static func telling(_ rows: [FlowSessionRecord], clockAhead: Double = 0) async throws -> DayTelling {
        var day = MadeDay()
        day.clockAhead = clockAhead
        let earlier = try day.open(at: -900, streamOffset: 7)
        try day.end(earlier, at: -800)
        day.startAgain()
        let run = try day.open(at: 0, streamOffset: offset)
        try day.read(run, through: 100)
        day.sessions = rows
        var page = DayPage(over: DayStore(day))
        return try await page.read(at: 100 + clockAhead)
    }

    // MARK: - Not known is not none

    @Test func `with no session service the sessions are not known`() async throws {
        let telling = try await Self.telling([Self.row(5)])
        let going = telling.sessionsGoingOn(in: nil)
        #expect(going.sessions == .unknown(.notCovered))
    }

    @Test func `while observing has stopped none is known to go on`() async throws {
        let telling = try await Self.telling([Self.row(5)])
        let going = try telling.sessionsGoingOn(in: Self.snapshot([Self.session(5)], notObservedSince: Clock.at(50)))
        #expect(going.sessions == .unknown(.notReported))
    }

    @Test func `before the first look the sessions are not known`() async throws {
        let going = try await Self.telling([]).sessionsGoingOn(in: Self.snapshot([], observedThrough: nil))
        #expect(going.sessions == .unknown(.notReported) && !going.isNone)
        #expect(try await Self.telling([]).sessionsGoingOn(in: .empty).sessions == .unknown(.notReported))
    }

    /// Where the store could not be read, nothing says who a session is. That one goes on is known all the same.
    @Test func `without the store each session is counted and none is named`() async throws {
        let store = DayStore()
        await store.fail(.readFailed)
        var page = DayPage(over: store)
        let going = try await page.read(at: 100).sessionsGoingOn(in: Self.snapshot([Self.session(5), Self.session(6)]))
        #expect(going.sessions == .known([]) && going.notStored == 2 && !going.isNone)
    }

    /// Who a session is does not change, so one read of the store that fails takes nothing away. Nor does a day whose
    /// connections must not be read.
    @Test func `the sessions stay named while the connections cannot be read`() async throws {
        var day = MadeDay()
        try day.read(day.open(at: 0, streamOffset: Self.offset), through: 100)
        day.sessions = try [Self.row(5)]
        let store = DayStore(day)
        let snapshot = try Self.snapshot([Self.session(5)])
        var page = DayPage(over: store)
        await store.close(.clearing(.underWay))
        let closed = try await page.read(at: 100)
        #expect(closed.closed == .clearing)
        #expect(closed.sessionsGoingOn(in: snapshot).named?.count == 1)
        await store.close(nil)
        try await page.read(at: 100)
        await store.fail(.readFailed)
        let failed = try await page.read(at: 160)
        #expect(failed.closed == .notReadable)
        #expect(failed.sessionsGoingOn(in: snapshot).named?.count == 1)
    }

    /// The store writes a new session some seconds after it was seen. Until then it has no identifier.
    @Test func `one that is not stored yet is counted, and comes later`() async throws {
        let snapshot = try Self.snapshot([Self.session(5), Self.session(6)])
        let first = try await Self.telling([Self.row(5)]).sessionsGoingOn(in: snapshot)
        #expect(first.named?.count == 1 && first.notStored == 1 && !first.isNone)
        let later = try await Self.telling([Self.row(5), Self.row(6)]).sessionsGoingOn(in: snapshot)
        #expect(later.named?.count == 2 && later.notStored == 0)
    }

    // MARK: - What is told of one

    /// It is the one that its connections name.
    @Test func `a session is the store's, and one that is over is left out`() async throws {
        let going = try await Self.telling([Self.row(5), Self.row(6)]).sessionsGoingOn(in: Self.snapshot([
            Self.session(5), Self.session(6, life: .ended(stillRunning: 1)),
        ]))
        let sessions = try #require(going.named)
        #expect(sessions.map(\.subject.session) == [Self.id(5)])
        let agent = ActorKey(of: .session(Self.root(5)))
        #expect(sessions.map(\.subject.id) == [ActorID(rawValue: MadeDay.uuid(of: agent.payload))])
        #expect(sessions.map(\.subject.name) == [.observed(ObservedString("Stored Agent"))])
        #expect(going.notStored == 0)
    }

    /// The store's clock may have been put right since Sight started, and the engine's never is. And the Mac's may be
    /// another one than both.
    @Test(arguments: [0.0, 3600]) func `its times are the Mac's clock's`(clockAhead: Double) async throws {
        var session = try Self.session(5, firstSeen: 10)
        session.activity.note(ActivityEvidence(kind: .process, moment: Clock.at(30 - Self.offset)))
        let gap = ObservationGap(
            from: Clock.at(12 - Self.offset), to: Clock.at(20 - Self.offset), reason: .sourceFailed
        )
        try session.gaps.count(#require(gap))
        let going = try await Self.telling([Self.row(5, firstSeen: 10)], clockAhead: clockAhead)
            .sessionsGoingOn(in: Self.snapshot([session]))
        let told = try #require(going.named?.first)
        #expect(told.start == .seenSince(Clock.at(10 + clockAhead)))
        #expect(told.activity.latest(.process) == .known(Clock.at(30 + clockAhead)))
        #expect(told.activity.latest(.connection) == .unknown(.notCovered))
        #expect(told.latestGapEnd == Clock.at(20 + clockAhead))
    }

    /// What this start of Sight has of runs.
    enum RunNow: CaseIterable {
        /// None: the pipeline has not opened one.
        case notYet
        case goingOn
        /// Its connections come from no source any more. The engine reads on, by the clock it had.
        case over
        /// It is over, and another was opened since with the clock that the engine's has now.
        case another
    }

    /// The run of the last start had another clock. It has no end until this start opens its own, or for a while
    /// longer: neither a crash nor a quit writes one.
    @Test(arguments: RunNow.allCases, [false, true])
    func `the engine's clock is that of this start's run, or the Mac's`(now: RunNow, isLastEnded: Bool) async throws {
        var day = MadeDay()
        day.clockAhead = 3600
        let last = try day.open(at: 0, streamOffset: 7)
        try day.read(last, through: 10)
        if isLastEnded {
            try day.end(last, at: 10)
        }
        day.startAgain()
        if now == .another {
            try day.end(day.open(at: 15, streamOffset: -9), at: 18)
        }
        if now != .notYet {
            let run = try day.open(at: 20, streamOffset: Self.offset)
            try day.read(run, through: 90)
            if now == .over {
                try day.end(run, at: 90)
            }
        }
        day.sessions = try [Self.row(5)]
        var session = try Self.session(5)
        session.activity.note(ActivityEvidence(kind: .process, moment: Clock.at(30)))
        var page = DayPage(over: DayStore(day))
        let going = try await page.read(at: 3700).sessionsGoingOn(in: Self.snapshot([session]))
        let shift = now == .notYet ? 0 : Self.offset + 3600
        #expect(going.named?.first?.activity.latest(.process) == .known(Clock.at(30 + shift)))
    }

    /// One that an earlier start of Sight saw is known since then, and one that was seen to start has begun.
    @Test func `since when it goes on is the store's word`() async throws {
        let going = try await Self.telling([Self.row(5, firstSeen: -500), Self.row(6, firstSeen: 30, isStart: true)])
            .sessionsGoingOn(in: Self.snapshot([Self.session(5), Self.session(6, firstSeen: 30)]))
        #expect(going.named?.map(\.start) == [.seenSince(Clock.at(-500)), .began(Clock.at(30))])
    }

    @Test func `one whose root is gone goes on by its other processes`() async throws {
        let going = try await Self.telling([Self.row(5)]).sessionsGoingOn(in: Self.snapshot([
            Self.session(5, life: .running(heldOpenBy: .otherProcessesOfTheAgent)),
        ]))
        #expect(going.named?.first?.subject.basis.sessionRootRunning == .known(false))
    }

    /// How sure it is, whether it runs unattended and what tells it from another are the engine's word. A session has
    /// been seen alive for as long as this start of Sight has seen it, whenever an earlier one first did.
    @Test func `what the engine noted of a session goes with it`() async throws {
        let day = UnattendedEvidence.longLived
        let facts = SessionAgentFacts(kind: .agent, surface: .cli, defaultScope: nil)
        var short = try Self.session(5, agent: facts)
        short.strength = .incomplete
        let long = try Self.session(6, firstSeen: 99 - day, agent: facts)
        let going = try await Self.telling([Self.row(5, firstSeen: -2 * day), Self.row(6, firstSeen: 99 - day)])
            .sessionsGoingOn(in: Self.snapshot([short, long]))
        let sessions = try #require(going.named)
        #expect(sessions.map(\.subject.basis.strength) == [.incomplete, .observed])
        #expect(sessions.map(\.unattended?.aliveForMoreThanADay) == [false, true])
        #expect(sessions.map(\.tellApart?.root) == [Self.root(5), Self.root(6)])
    }
}

extension SessionsGoingOnTests {
    // MARK: - Whose places are not kept

    /// What may be a browser's and is not known to be is not among them.
    @Test func `the sessions of a browser are named, and so are those that are over`() async throws {
        let listed = MadeDay.Maker.mail(webView: true).signing
        let other = FlowFact.known(SigningIdentity(
            signingIdentifier: ObservedString("com.example.agent"),
            teamIdentifier: ObservedString("EXAMPLE123"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
        let telling = try await Self.telling([
            Self.row(5, signing: listed), Self.row(6, signing: listed, ended: 50), Self.row(7, signing: other),
            Self.row(8),
        ])
        #expect(telling.sessions.browsers == [Self.id(5), Self.id(6)])
        #expect(try await Self.telling([]).sessions.browsers.isEmpty)
        // Of the last the store has no signature, so it may have been one's.
        #expect([5, 6, 7, 8, 9].map { telling.sessions.unkeptPlaces(of: Self.id($0)) } == [
            .treatedAsBrowser(.listedSignature), .treatedAsBrowser(.listedSignature), .noReasonNow, .notToldInTime,
            .noReasonNow,
        ])
    }

    @Test func `why no place is kept goes by what the list says of the program`() {
        let reasons: [SessionBrowserStanding: UnkeptPlaces] = [
            .listedBySignature: .treatedAsBrowser(.listedSignature),
            .inDefaultBrowser: .treatedAsBrowser(.defaultBrowser), .inAddedApp: .treatedAsBrowser(.addedApp),
            .notABrowser: .noReasonNow, .mayBeABrowser: .notToldInTime, .rootNotKnown: .notToldInTime,
            .pathGoneByAge: .noReasonNow,
        ]
        for standing in SessionBrowserStanding.allCases {
            #expect(UnkeptPlaces(standing) == reasons[standing])
        }
    }

    // MARK: - How far it was read

    /// The engine's moment, told by the Mac's clock as the rest of the day is.
    @Test(arguments: [0.0, 3600])
    func `how far the processes were read is the engine's to say`(clockAhead: Double) async throws {
        let telling = try await Self.telling([], clockAhead: clockAhead)
        let going = telling.sessionsGoingOn(in: Self.snapshot([]))
        #expect(going.observedThrough == .known(Clock.at(100 + clockAhead)))
        #expect(telling.sessionsGoingOn(in: nil).observedThrough == .unknown(.notCovered))
        let stopped = telling.sessionsGoingOn(in: Self.snapshot([], notObservedSince: Clock.at(50)))
        #expect(stopped.observedThrough == .unknown(.notReported))
    }

    // MARK: - Where it works

    /// Two projects of one name have their parent beside them, and one that is alone has not.
    @Test func `projects are named as those shown together need`() async throws {
        let rows = try [5, 6, 7, 8, 9].map { try Self.row($0) }
        let going = try await Self.telling(rows).sessionsGoingOn(in: Self.snapshot([
            Self.session(5, in: "/opt/one/site"), Self.session(6, in: "/opt/two/site"),
            Self.session(7, in: "/opt/one/other"), Self.session(8, in: "/Users/example"), Self.session(9),
        ]))
        #expect(going.named?.map(\.project) == [
            .named(ObservedString("site"), parent: .named(ObservedString("one"))),
            .named(ObservedString("site"), parent: .named(ObservedString("two"))),
            .named(ObservedString("other"), parent: nil),
            .none,
            .notKnown,
        ])
    }

    // MARK: - What it runs inside

    static func process(_ path: String?) -> HostProcess {
        HostProcess(
            process: ProcessKey(pid: 40, startMicroseconds: 1_796_750_000_000_000),
            executablePath: path.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            signing: .unknown(.notReported)
        )
    }

    static func app(_ bundle: String) -> HostApp {
        .app(process(nil), bundlePath: ObservedString(bundle))
    }

    /// Where the engine found an app or a program, it is named, and nothing else is ever taken for one. A path that was
    /// cut may have lost some of the name.
    @Test(arguments: [
        (app("/Applications/Example Editor.app"), .app(ObservedString("Example Editor"))),
        (app("/opt/\u{200B}.app"), .notKnown),
        (app("/opt/" + String(repeating: "n", count: ObservedString.byteLimit) + ".app"), .notKnown),
        (.program(process("/opt/example/bin/tmux")), .program(ObservedString("tmux"))),
        (.program(process(nil)), .notKnown),
        // A shell, an interpreter or a launcher with no app above it says nothing to a person.
        (.program(process("/bin/zsh")), AgentRun.Host.none),
        (.program(process("/opt/example/bin/python3.13")), AgentRun.Host.none),
        (.program(process("/usr/bin/env")), AgentRun.Host.none),
        // An app is named, whatever its folder is called.
        (app("/Applications/fish.app"), .app(ObservedString("fish"))),
        (.launchd, AgentRun.Host.none),
        (.notKnown(.parentGone), .notKnown),
    ] as [(HostApp, AgentRun.Host)])
    func `a session runs inside what it was started from, while that runs`(
        host: HostApp, told: AgentRun.Host
    ) async throws {
        var session = try Self.session(5, host: host)
        let telling = try await Self.telling([Self.row(5)])
        #expect(telling.sessionsGoingOn(in: Self.snapshot([session])).named?.map(\.host) == [told])
        guard host.process != nil else { return }
        session.hostHasExited = true
        #expect(telling.sessionsGoingOn(in: Self.snapshot([session])).named?.map(\.host) == [AgentRun.Host.none])
    }
}
