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
/// One thing is not the same, and has its test: a program that may be an agent is told as the program it is.
@Suite(.timeLimit(.minutes(25)))
struct SampleDayToldTests {
    let day: LivedSampleDay
    let sample: DemoActivity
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
        sampleInputs = sample.inputs(through: LivedSampleDay.scenario.now)
    }

    /// The words of the pages, as the copy guide's examples write them.
    private static let context = SentenceContext(
        reserved: LivedSampleDay.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: MadeServices.suffixes,
        formatter: SightFormatter(
            locale: Locale(identifier: "en_GB"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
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
        let told = Self.lines(day.whole.inputs, at: now, depth)
        #expect(told.count > (depth == .glance ? 25 : 100))
        #expect(told == Self.lines(sampleInputs, at: now, depth))
        // Sight only looked, so no line of the day says that anything was said.
        #expect(Self.verb(day.whole.inputs) == .connected)
    }

    @Test func `the Network page's rows and sentences read the same`() throws {
        let told = try Self.network(day.whole.inputs, at: now)
        #expect(told.rows.count > 20)
        #expect(try told == Self.network(sampleInputs, at: now))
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
        let told = Self.programs(day.whole.inputs, at: now)
        let sampled = Self.programs(sampleInputs, at: now)
        #expect(told.count > 5)
        #expect(told.map(\.text).sorted() == sampled.map(\.text).sorted())
        let others = Set(sampled.filter { $0.kind != .possibleAgent }.map(\.text))
        #expect(told.map(\.text).filter(others.contains) == sampled.map(\.text).filter(others.contains))
    }

    @Test func `the figures of Glance's actors are the same`() {
        let told = Self.actors(day.whole.inputs, at: now)
        #expect(told.count == 10)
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
            #expect(Self.lines(day.along.inputs, at: now, depth) == Self.lines(day.whole.inputs, at: now, depth))
        }
        #expect(try Self.network(day.along.inputs, at: now) == Self.network(day.whole.inputs, at: now))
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

    /// The timeline's lines, newest first, as the page shows them and as it reads them aloud.
    static func lines(_ inputs: [BurstGrouper.Input], at now: Date, _ depth: Depth) -> [String] {
        ConnectionTimeline.lines(
            of: BurstGrouper.group(inputs), at: DemoActivity.watermark(at: now), depth: depth, context: context,
            verb: verb(inputs)
        ).map { line in
            let texts = [SentenceReading.Kind.styled, .plain].map { line.sentence.reading($0).text }
            return ([context.formatter.clockTime(line.time)] + texts).joined(separator: " | ")
        }
    }

    /// The verb the page takes for the day, by what the day's sources cover.
    static func verb(_ inputs: [BurstGrouper.Input]) -> ConnectionVerb {
        var coverage = TimelineCoverage()
        for input in inputs {
            switch input {
            case let .connection(record): coverage.count(record)
            case let .lookedOnly(stretch): coverage.count(stretch)
            case .gap, .watermark: break
            }
        }
        return coverage.verb
    }

    /// The destinations list in words: its sentences, then each row's cells.
    struct Network: Equatable {
        let sentences: [String?]
        let rows: [String]
    }

    static func network(_ inputs: [BurstGrouper.Input], at now: Date) throws -> Network {
        let day = ledger(inputs, at: now)
        let source = ProviderCapabilities.sampling.coverage.existence
        let summary = try #require(LedgerSummary(day, source: source, beganAtErase: false, context: context))
        let sentences = [summary.headline, summary.stopped, summary.closing] + summary.notes
        let rows = LedgerFold(day, isOpen: true, context: context).all.map { entry in
            let row = DestinationRow(entry, context: context)
            return [
                row.group.title, row.title.sentence.text, row.detail?.sentence.text ?? "-", row.users.text.text,
                row.data.text, row.firstSeen.text, row.status.text, "\(entry.connections)",
            ].joined(separator: " | ")
        }
        return Network(sentences: sentences.map { $0?.text }, rows: rows)
    }

    private static func ledger(_ inputs: [BurstGrouper.Input], at now: Date) -> LedgerDay {
        var ledger = DestinationLedger(start: LivedSampleDay.scenario.dayStart)
        ledger.apply(inputs)
        return ledger.day(at: now)
    }

    /// The programs list in words: each program's row, and the one for what never left this Mac.
    static func programs(_ inputs: [BurstGrouper.Input], at now: Date) -> [(kind: Subject.Kind?, text: String)] {
        let day = ledger(inputs, at: now)
        let programs = LedgerByProgram(day)
        var rows: [(kind: Subject.Kind?, text: String)] = []
        for program in ProgramFold(programs, isOpen: true, context: context).shown {
            let row = ProgramRow(program, of: day, context: context)
            let counts = [row.title, row.moreWhenClosed, row.moreWhenOpened].map { $0?.text ?? "-" }
            let lines = row.lines.map { [$0.place.sentence.text, $0.network?.text ?? "-"].joined(separator: ", ") }
            let words = [row.name.text] + counts + lines + row.notes.map(\.text) + [row.lastSeen]
            rows.append((row.kind, words.joined(separator: " | ")))
        }
        if let thisMac = ThisMacRow(programs, of: day, context: context) {
            rows.append((nil, [thisMac.sentence.text, thisMac.lastSeen].joined(separator: " | ")))
        }
        return rows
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
