// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
@testable import SightExplain
import SightNet
import Testing

/// The sample day through the real pipeline and a real file, told to a page (store.md §15.12), against the same day as
/// demo mode states it for a Mac with the sampling provider alone (`DemoObserver.sampler`). Every page and picture is
/// built on that day, so what is the same here is what live mode shows as the pictures do.
///
/// Two things are not the same, and each has its test: a program that may be an agent is told as the program it is, and
/// an app of the registry, Cursor, by the name of its bundle.
@Suite(.timeLimit(.minutes(25)))
struct SampleDayToldTests {
    let day: LivedSampleDay
    let sample: DemoActivity
    /// What the sample tells a page, but that the registry's app is called as the store has it.
    let sampleInputs: [BurstGrouper.Input]
    let now = LivedSampleDay.scenario.now

    init() async throws {
        day = try await LivedSampleDay.lived.value
        sample = try DemoActivity(
            scenario: LivedSampleDay.scenario,
            suffixes: MadeServices.suffixes,
            registry: LivedSampleDay.registry,
            observer: .sampler
        )
        sampleInputs = try sample.inputs(through: LivedSampleDay.scenario.now).map(Self.withStoredName)
    }

    /// What the pages say of the day.
    private static let pages = PageWords(
        dayStart: LivedSampleDay.scenario.dayStart,
        mark: DemoActivity.watermark(at: LivedSampleDay.scenario.now),
        source: .sampling
    )

    // MARK: The inputs

    /// Everything a page is told of a connection, but for who made it.
    @Test func `each connection is told as the sample has it`() throws {
        let told = Self.latest(day.whole.inputs)
        let sampled = Self.latest(sampleInputs)
        #expect(sampled.count > 250)
        #expect(Set(told.keys) == Set(sampled.keys))
        for (id, sampled) in sampled {
            let told = try #require(told[id])
            #expect(try told == Self.connection(sampled, by: told.subject))
        }
    }

    /// Who made each: its name, what it is, whether it is a session's and what that rests on. The identifiers are the
    /// store's own, one for each of the sample's.
    @Test func `each connection is told to be the same actor's`() throws {
        let told = Self.latest(day.whole.inputs)
        var actors: [ActorID: Set<ActorID>] = [:]
        var sessions: [SessionID: Set<SessionID?>] = [:]
        for (id, sampled) in Self.latest(sampleInputs) where sampled.subject.kind != .possibleAgent {
            let told = try #require(told[id]).subject
            let sampled = sampled.subject
            #expect(told.name == sampled.name && told.kind == sampled.kind && told.account == sampled.account)
            #expect(told.basis.strength == sampled.basis.strength)
            #expect(told.basis.sessionRootRunning == sampled.basis.sessionRootRunning)
            #expect(told.basis.rule == sampled.basis.rule)
            actors[sampled.id, default: []].insert(told.id)
            if let session = sampled.session {
                sessions[session, default: []].insert(told.session)
            } else {
                #expect(told.session == nil)
            }
        }
        #expect(actors.count == 9 && sessions.count == 4)
        for given in [actors.values.map(\.count), sessions.values.map(\.count)] {
            #expect(given.allSatisfy { $0 == 1 })
        }
        #expect(Set(actors.values.flatMap(\.self)).count == actors.count)
        #expect(Set(sessions.values.flatMap(\.self)).count == sessions.count)
    }

    /// The store says of the processes too when Sight was not running, which demo mode leaves out. It does not keep how
    /// far they were read, and Sight ran before midnight already.
    @Test func `the time Sight was not running, and the times it only looked, are the sample's`() throws {
        let gaps = Self.gaps(day.whole.inputs)
        let sampled = Self.gaps(sampleInputs)
        #expect(sampled.count == 1)
        #expect(gaps.filter { $0.stream == .connections } == sampled)
        #expect(gaps.filter { $0.stream == .processes }.map(\.from) == sampled.map(\.from))
        #expect(gaps.filter { $0.stream == .processes }.map(\.to) == sampled.map(\.to))
        #expect(try looks(day.whole.inputs) == looks(sampleInputs))
        guard case let .watermark(mark) = try #require(day.whole.inputs.last) else {
            Issue.record("What a page is told last is not a watermark.")
            return
        }
        #expect(mark == Watermark(connections: .known(now), processes: .unknown(.notReported), now: now))
    }

    // MARK: The pages

    /// At each depth: the lines at 1×, one for a program in each hour, the rows at 4× and at 16×.
    @Test(arguments: Depth.allCases)
    func `the Activity page's lines read the same`(_ depth: Depth) {
        let told = Self.pages.lines(day.whole.inputs, depth)
        #expect(told.count > (depth == .glance ? 25 : 100))
        #expect(told == Self.pages.lines(sampleInputs, depth))
        // Sight only looked, so no line of the day says that anything was said.
        #expect(PageWords.verb(day.whole.inputs) == .connected)
    }

    @Test func `the Network page's rows and sentences read the same`() throws {
        let told = try Self.pages.network(day.whole.inputs)
        #expect(told.rows.count > 20)
        #expect(try told == Self.pages.network(sampleInputs))
        // How the day was looked at, and whose processes, which the page says over its list.
        let demo = DemoDayTelling(scenario: LivedSampleDay.scenario, activity: sample)
        let sampled = demo.tell(from: nil, at: now).inputs
        let telling = try #require(day.whole.telling)
        #expect(telling.inputs.coverage == sampled.coverage && sampled.coverage == .sampled)
        #expect(telling.inputs.isOwnProcessesOnly && sampled.isOwnProcessesOnly)
    }

    /// A day of addresses alone is listed by program. One that may be an agent stands before the other programs in demo
    /// mode, and here among them.
    @Test func `the Network page's programs read the same`() {
        let told = Self.pages.programs(day.whole.inputs)
        let sampled = Self.pages.programs(sampleInputs)
        #expect(told.count > 5)
        #expect(told.map(\.text).sorted() == sampled.map(\.text).sorted())
        let others = Set(sampled.filter { $0.kind != .possibleAgent }.map(\.text))
        #expect(told.map(\.text).filter(others.contains) == sampled.map(\.text).filter(others.contains))
    }

    @Test func `the figures of Glance's actors are the same`() {
        let told = Self.actors(day.whole.inputs, at: now)
        // Claude Code's two sessions have figures of their own.
        #expect(told.count == 11)
        #expect(told == Self.actors(sampleInputs, at: now))
    }

    /// The looks find each session some seconds after its first process began, and the bot's is older than the day. So
    /// demo mode's three are the three that are told (`SessionBeginnings`).
    @Test func `the sessions that started in the day are the sample's`() throws {
        let sampled = sample.sessionStarts(through: now)
        #expect(sampled.count == 3)
        for told in [day.whole.telling, day.along.telling] {
            let told = try #require(told)
            #expect(told.begun.map(\.start) == sampled.map(\.start))
            #expect(told.begun.map(\.isToTheSecond) == sampled.map(\.isToTheSecond))
            #expect(told.begun.map(\.project) == sampled.map(\.project))
            #expect(told.begun.map(\.subject.name) == sampled.map(\.subject.name))
            #expect(told.begun.map(\.subject.kind) == sampled.map(\.subject.kind))
            #expect(told.closed == nil && told.unreadable == 0)
            // Each is the session its connections name.
            let sessions = Set(Self.latest(day.whole.inputs).values.compactMap(\.subject.session))
            #expect(told.begun.allSatisfy { $0.subject.session.map(sessions.contains) ?? false })
        }
    }

    /// The page was open since eight and asked every ten minutes, a part at a time.
    @Test func `a page that was open all along has what one opened now has`() throws {
        #expect(day.along.books == 1 && day.whole.books == 1)
        #expect(day.along.parts > 13 && day.whole.parts > 5)
        #expect(Self.latest(day.along.inputs) == Self.latest(day.whole.inputs))
        #expect(Self.gaps(day.along.inputs) == Self.gaps(day.whole.inputs))
        for depth in Depth.allCases {
            #expect(Self.pages.lines(day.along.inputs, depth) == Self.pages.lines(day.whole.inputs, depth))
        }
        #expect(try Self.pages.network(day.along.inputs) == Self.pages.network(day.whole.inputs))
        #expect(Self.actors(day.along.inputs, at: now) == Self.actors(day.whole.inputs, at: now))
    }

    // MARK: What is not the same

    /// Demo mode states that a program may be an agent. A stored connection says which program made it, and nothing of
    /// what else it may be: that is found from its processes, and the Agents page is told of it from there.
    @Test func `a possible agent is told as the program it is`() throws {
        let told = Self.latest(day.whole.inputs)
        let sampled = Self.latest(sampleInputs).filter { $0.value.subject.kind == .possibleAgent }
        #expect(sampled.count == 3)
        for (id, sampled) in sampled {
            let subject = try #require(told[id]).subject
            #expect(subject.kind == .program && subject.name == sampled.subject.name)
        }
    }

    /// Demo mode states that Cursor is the registry's app of that name, which has an agent inside. A stored connection
    /// says which app made it, and its name is the bundle's: that the registry lists the app is not known there yet, so
    /// a live day marks it only while an agent runs in it.
    @Test func `the registry's app is told by its bundle's name`() throws {
        let told = Self.latest(day.whole.inputs)
        let sampled = Self.latest(sample.inputs(through: now)).filter(\.value.subject.isRegisteredApp)
        #expect(!sampled.isEmpty)
        for id in sampled.keys {
            let subject = try #require(told[id]).subject
            #expect(subject.kind == .app && subject.name == .observed(ObservedString("Cursor")))
        }
    }
}

private extension Subject {
    var isRegisteredApp: Bool {
        guard case .registered = name else { return false }
        return kind == .app
    }
}

// MARK: - What is compared

private extension SampleDayToldTests {
    /// Each connection as its last record has it.
    static func latest(_ inputs: [BurstGrouper.Input]) -> [ConnectionID: ConnectionActivity] {
        var latest: [ConnectionID: ConnectionActivity] = [:]
        for case let .connection(record) in inputs {
            latest[record.id] = record
        }
        return latest
    }

    static func gaps(_ inputs: [BurstGrouper.Input]) -> [StreamGap] {
        var gaps: [StreamGap] = []
        for case let .gap(gap) in inputs {
            gaps.append(gap)
        }
        return gaps
    }

    /// The stretches of the day in which connections were only looked for, each as it was told last.
    func looks(_ inputs: [BurstGrouper.Input]) throws -> [LookedOnly] {
        var looks: [Date: LookedOnly] = [:]
        for case let .lookedOnly(stretch) in inputs {
            looks[stretch.from] = stretch
        }
        let midnight = LivedSampleDay.scenario.dayStart
        return try looks.values.sorted { $0.from < $1.from }.map { stretch in
            try #require(LookedOnly(from: max(stretch.from, midnight), to: stretch.to, interval: stretch.interval))
        }
    }

    /// The same input, but that an app of the registry has the name of its bundle, as a stored connection's has.
    static func withStoredName(_ input: BurstGrouper.Input) throws -> BurstGrouper.Input {
        guard case let .connection(record) = input, record.subject.isRegisteredApp,
              case let .registered(entry) = record.subject.name else { return input }
        let subject = record.subject
        let basis = Subject.Basis(strength: subject.basis.strength, rule: nil, sessionRootRunning: nil)
        return try .connection(connection(record, by: Subject(
            id: subject.id, session: nil, kind: .app, name: .observed(entry.name), basis: basis,
            account: subject.account
        )))
    }

    /// The same connection, made by another subject.
    static func connection(_ record: ConnectionActivity, by subject: Subject) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: record.id, subject: subject, tool: record.tool, destination: record.destination,
            remote: record.remote, direction: record.direction, bytes: record.bytes, firstSeen: record.firstSeen,
            firstSeenIsStart: record.firstSeenIsStart, lastSeen: record.lastSeen, end: record.end,
            firstContact: record.firstContact, verdict: record.verdict, reason: record.reason, hold: record.hold,
            coverage: record.coverage, interval: record.interval
        )
    }

    /// An actor of the day by its name, with its figures.
    struct Figures: Equatable {
        let name: Subject.Name
        let connections: Figure<Int>
        let totals: ServiceTotals
        let isBrowser: Bool
        let isOnlineNow: Bool
        let latestActivity: Date
    }

    static func actors(_ inputs: [BurstGrouper.Input], at now: Date) -> [Figures] {
        let seen = DemoObserver.sampler.capabilities
        let today = ActorsToday(
            inputs,
            dayStart: LivedSampleDay.scenario.dayStart,
            connections: .seen(seen.coverage, areDecided: seen.canEnforce),
            at: now
        )
        return today.actors.map { actor in
            Figures(
                name: actor.subject.name,
                connections: actor.connections,
                totals: actor.totals,
                isBrowser: actor.isBrowser,
                isOnlineNow: actor.isOnlineNow,
                latestActivity: actor.latestActivity
            )
        }
    }
}
