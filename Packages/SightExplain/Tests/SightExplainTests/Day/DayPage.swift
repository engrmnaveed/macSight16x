// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// A page that asks a day's source as the pages do: it goes on from where it stands, asks again at once while there is
/// more, and begins again with each new book.
struct DayPage {
    let days: StoredDays
    private(set) var position: LedgerPosition?
    /// Everything the book it holds has told, by answer.
    private(set) var answers: [[BurstGrouper.Input]] = []
    private(set) var latest: DayTelling?
    /// How many books it was given.
    private(set) var books = 0
    /// Of each answer it was ever given, whether it covers the person's own processes alone.
    private(set) var covers: [Bool] = []
    private var grouper = BurstGrouper()
    private var closed: [Burst] = []
    /// What the book adds up to by actor, kept from answer to answer.
    private(set) var sums = ActorsLedger(dayStart: Clock.start, treatedAsBrowsers: [])

    init(_ days: StoredDays) {
        self.days = days
    }

    /// The source of a page over a store, on a Mac whose midnight is `Clock.start`.
    static func days(over store: DayStore, names: DayNames = .made, partSize: Int = 2000) -> StoredDays {
        StoredDays(store: store, sources: [.sampling], names: names, partSize: partSize) { _ in Clock.start }
    }

    init(over store: DayStore, names: DayNames = .made, partSize: Int = 2000) {
        self.init(Self.days(over: store, names: names, partSize: partSize))
    }

    /// Reads the day as it stands at a moment.
    @discardableResult
    mutating func read(at moment: Double) async throws -> DayTelling {
        let before = books
        while true {
            let telling = try await days.tell(from: position, at: Clock.at(moment))
            take(telling)
            guard telling.inputs.hasMore else { return telling }
            // A part that moves nothing on would be asked for for ever, and so would one new book after another.
            try #require(telling.inputs.follows != telling.inputs.position && books < before + 10)
        }
    }

    /// Takes one answer in.
    mutating func take(_ telling: DayTelling) {
        let inputs = telling.inputs
        if inputs.follows == nil {
            books += 1
            (answers, grouper, closed) = ([], BurstGrouper(), [])
            sums = ActorsLedger(dayStart: inputs.position.book.start, treatedAsBrowsers: [])
        } else {
            #expect(inputs.follows == position)
        }
        position = inputs.position
        latest = telling
        covers.append(inputs.isOwnProcessesOnly)
        answers.append(inputs.inputs)
        closed += grouper.apply(inputs.inputs)
        sums.apply(inputs.inputs)
    }

    /// Everything the book has told.
    var inputs: [BurstGrouper.Input] {
        answers.flatMap(\.self)
    }

    /// The records it was told, in order.
    var records: [ConnectionActivity] {
        inputs.compactMap(\.record)
    }

    /// The records of one connection.
    func records(of number: Int) -> [ConnectionActivity] {
        records.filter { $0.id == MadeDay.id(number) }
    }

    /// The gaps in the connections it was told, in time order.
    var gaps: [StreamGap] {
        inputs.compactMap { input -> StreamGap? in
            guard case let .gap(gap) = input, gap.stream == .connections else { return nil }
            return gap
        }
        .sorted { $0.from < $1.from }
    }

    /// The stretches in which a source only looked, each as it was told last, in time order.
    var stretches: [LookedOnly] {
        var stretches: [Date: LookedOnly] = [:]
        for case let .lookedOnly(stretch) in inputs {
            stretches[stretch.from] = stretch
        }
        return stretches.values.sorted { $0.from < $1.from }
    }

    var bursts: [Burst] {
        (closed + grouper.bursts).sorted { $0.id < $1.id }
    }

    /// How far the connections were read, in seconds, or `nil` when that is not known.
    var readThrough: Double? {
        guard case let .watermark(watermark)? = answers.last?.last,
              case let .known(through) = watermark.connections else { return nil }
        return through.timeIntervalSince(Clock.start)
    }

    func ledger(at moment: Double) -> LedgerDay {
        var ledger = DestinationLedger(start: position?.book.start ?? Clock.start)
        for answer in answers {
            ledger.apply(answer)
        }
        return ledger.day(at: Clock.at(moment))
    }

    /// What the day adds up to by actor, kept from answer to answer.
    func actors(at moment: Double) -> ActorsToday {
        ActorsToday(sums, connections: AgentsReading.knowsAll, at: Clock.at(moment))
    }

    /// The sums of a page that was told of this book and never of another.
    var sumsOfTheBook: ActorsLedger {
        answers.reduce(into: ActorsLedger(
            dayStart: position?.book.start ?? Clock.start,
            treatedAsBrowsers: []
        )) { sums, answer in
            sums.apply(answer)
        }
    }

    /// The same of everything the book has told, given at once.
    func actorsOfTheWhole(at moment: Double) -> ActorsToday {
        ActorsToday(inputs, dayStart: position?.book.start ?? Clock.start, at: Clock.at(moment))
    }
}

extension BurstGrouper.Input {
    /// The connection it is, if it is one.
    var record: ConnectionActivity? {
        guard case let .connection(record) = self else { return nil }
        return record
    }

    /// Whether it is a stretch in which a source only looked.
    var isLookedOnly: Bool {
        guard case .lookedOnly = self else { return false }
        return true
    }
}

extension DayNames {
    /// The names most tests go by: the listed browser, and no agent.
    static let made = made()

    static func made(
        agents: [RegistryEntry] = [],
        browsers: BrowserList = MadeDay.Maker.browsers,
        services: DestinationKnowledgeBase? = nil
    ) -> DayNames {
        DayNames(agents: agents, browsers: browsers, services: services)
    }
}
