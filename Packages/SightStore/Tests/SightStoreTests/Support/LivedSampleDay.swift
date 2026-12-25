// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightDemo
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The sample day that every page and picture is built on, lived for real: the pipeline is told of it as the sampling
/// provider would tell it, writes it into a file, and the file is told to a page.
///
/// Sight runs from ten minutes before midnight, looks every five seconds, quits at 03:25, and starts again at 07:41 on
/// the same file. At 10:02 the day is read twice: by a page that was open since eight and asked every ten minutes, and
/// by one that asks for the first time.
struct LivedSampleDay {
    /// The day of the copy guide, from `Made.time(0)`, which is a midnight.
    static let scenario = DemoScenario(now: Made.time(Double(SampleDay.now)))

    /// The registry the app bundles, which names three of the day's agents.
    static let registry = try? AgentRegistry(decoding: MadeServices.bundled("Resources/Registry/agents.json"))

    /// What the page that was open since eight was told, and what one that asks at 10:02 is.
    let along: ToldPage
    let whole: ToldPage

    /// The day, lived once for all the tests that read it.
    static let lived = Task { try await live() }

    private static let interval = 5

    private static func live() async throws -> LivedSampleDay {
        let actors = try SampleDayActors(scenario, registry: #require(registry))
        let folder = try TemporaryFolder()
        let file = folder.file("Sight.sqlite")
        let events = try events()

        let first = try await SightDatabase.open(at: file)
        var bench = StoreBench(FlowStore(database: first), actors, at: -600)
        await bench.subscribeToSample(every: interval)
        for second in stride(from: -600 + interval, through: DemoHistory.absence.from, by: interval) {
            await bench.look(events[second] ?? [], every: interval, at: second)
        }
        _ = await bench.quit()
        first.close()

        let database = try await SightDatabase.open(at: file)
        defer { database.close() }
        let store = FlowStore(database: database)
        let names = DayNames(agents: registry?.entries ?? [], browsers: actors.browsers)
        func page() -> ToldPage {
            ToldPage(StoredDays(store: store, sources: [.sampling], names: names, partSize: 50) { _ in Made.time(0) })
        }
        bench = StoreBench(store, actors, at: Double(DemoHistory.absence.to))
        await bench.subscribeToSample(every: interval)
        var along = page()
        for second in stride(from: DemoHistory.absence.to + interval, through: SampleDay.now, by: interval) {
            await bench.look(events[second] ?? [], every: interval, at: second)
            if second >= SampleDay.at(8, 0), second.isMultiple(of: 600) {
                try await along.read(at: Made.time(Double(second)))
            }
        }
        await bench.commit()
        try await along.read(at: scenario.now)
        var whole = page()
        try await whole.read(at: scenario.now)
        return LivedSampleDay(along: along, whole: whole)
    }

    /// What the looks of the day find, by the second of the look: the person's own connections, each as it appears and
    /// as it is found gone. That one is still open is no news, and the provider sends none.
    private static func events() throws -> [Int: [ConnectionEvent]] {
        let own = Set(scenario.processes.filter { $0.ownerUserID == .known(SampleDay.personUserID) }.map(\.key))
        var events: [Int: [ConnectionEvent]] = [:]
        for life in scenario.connectionLives {
            guard case let .known(process) = life.final.process, own.contains(process) else { continue }
            for sighting in life.sightings(from: scenario.dayStart, every: interval, until: scenario.now) {
                let second = Int(sighting.time.timeIntervalSince(scenario.dayStart))
                switch sighting.event {
                case let .appeared(record): events[second, default: []].append(.appeared(sampled(record)))
                case let .ended(record): events[second, default: []].append(.ended(sampled(record)))
                case .updated, .gap, .resynchronized, .lookedAt: break
                }
            }
        }
        return events
    }

    /// A record as the sampling provider gives it, by its own clock.
    private static func sampled(_ record: ObservedConnection) -> ObservedConnection {
        func streamTime(_ time: Date) -> Date {
            StoreBench.streamTime(time.timeIntervalSince(scenario.dayStart))
        }
        var sampled = record
        sampled.source = .sampling
        sampled.sighted = true
        sampled.firstSeen = streamTime(record.firstSeen)
        sampled.lastSeen = streamTime(record.lastSeen)
        sampled.end = record.end.map { ConnectionEnd(time: streamTime($0.time), isExact: $0.isExact) }
        return sampled
    }
}

private extension StoreBench {
    init(_ store: FlowStore, _ actors: SampleDayActors, at now: Double) {
        self.init(store, [], browsers: actors.browsers, agents: actors.agents, at: now)
        sample = actors
    }

    /// Subscribes as Sight starts, when the first look finds the sessions that are running already.
    mutating func subscribeToSample(every interval: Int) async {
        let running = (sample?.sessions ?? []).filter { Double($0.found(every: interval)) <= now }
        await subscribe(sessions: running.map { $0.seen(at: Self.streamTime(now)) })
    }

    /// Time goes by until a look, which finds what it finds.
    mutating func look(_ events: [ConnectionEvent], every interval: Int, at second: Int) async {
        await pass(Double(second) - now)
        for session in sample?.sessions ?? [] where session.found(every: interval) == second {
            let time = Self.streamTime(now)
            core.take(.opened(session.seen(at: time), at: time), at: moment)
        }
        for event in events {
            core.take(event, from: .sampling, at: moment)
        }
        await endLook()
    }
}

/// A page that reads a stored day to its end each time it asks, and goes on from there the next time.
struct ToldPage {
    private let days: StoredDays
    private var position: LedgerPosition?
    /// Everything the book it holds has told.
    private(set) var inputs: [BurstGrouper.Input] = []
    /// The latest answer.
    private(set) var telling: DayTelling?
    /// How many books it was given, and how often it asked for a part.
    private(set) var books = 0
    private(set) var parts = 0

    init(_ days: StoredDays) {
        self.days = days
    }

    /// The connections it was told of, each as often as it was.
    var connections: [ConnectionActivity] {
        inputs.compactMap { input in
            guard case let .connection(record) = input else { return nil }
            return record
        }
    }

    mutating func read(at moment: Date) async throws {
        let before = books
        while true {
            let told = try await days.tell(from: position, at: moment)
            if told.inputs.follows == nil {
                (books, inputs) = (books + 1, [])
            }
            parts += 1
            inputs += told.inputs.inputs
            telling = told
            guard told.inputs.hasMore else { break }
            // A part that moves nothing on would be asked for for ever, and so would one new book after another.
            try #require(told.inputs.position != position && books < before + 10)
            position = told.inputs.position
        }
        position = telling?.inputs.position
    }
}
