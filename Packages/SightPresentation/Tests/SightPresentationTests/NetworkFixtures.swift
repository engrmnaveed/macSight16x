// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
import SightPolicy
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// The sample day as the Network feed's tests read it, and books made up from its connections.
@MainActor
enum NetworkDay {
    nonisolated static let now = ActivityDemoTests.scenario.now
    nonisolated static let midnight = ActivityDemoTests.scenario.dayStart

    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second))
    }

    static func network() throws -> DemoDayTelling {
        try DemoDayTelling(scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity())
    }

    /// A feed of a source of these inputs, with the guide's words and a clock a test moves, that reads each minute.
    static func feed(
        context: SentenceContext = ActivityDemoTests.context,
        clock: ActivityFeedTests.Clock = .init(now),
        connectivity: ActivityConnectivity? = nil,
        limit: Gate? = nil,
        coverage: DayCoverage = .names(.exact),
        _ inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs
    ) -> NetworkFeed {
        feed(
            of: .giving(coverage: coverage, inputs), context: context, clock: clock, connectivity: connectivity,
            limit: limit
        )
    }

    /// A feed of a source. The limit of a read never passes unless a test gives `limit` and lets it through, so that no
    /// test depends on how long a read takes.
    static func feed(
        of source: DaySource,
        context: SentenceContext = ActivityDemoTests.context,
        clock: ActivityFeedTests.Clock = .init(now),
        refresh: DayRefresh = .everyMinute,
        connectivity: ActivityConnectivity? = nil,
        limit: Gate? = nil
    ) -> NetworkFeed {
        NetworkFeed(
            source: source,
            agentsInside: nil,
            context: context,
            refresh: refresh,
            connectivity: connectivity,
            now: { clock.now },
            waitForLimit: {
                if let limit {
                    await limit.pass()
                } else {
                    await AgentsDay.untilCancelled()
                }
            }
        )
    }

    static func keeper(
        _ inputs: @escaping @Sendable (LedgerPosition?, Date) async -> LedgerInputs
    ) -> LedgerKeeper {
        LedgerKeeper(source: .giving(inputs), context: ActivityDemoTests.context)
    }

    /// The page the feed makes of the sample day at a moment, read once, and after "Show all" where that `isOpen`.
    static func page(at moment: Date = now, isOpen: Bool = false) async throws -> NetworkPage? {
        let network = try network()
        let feed = feed(clock: .init(moment)) { network.inputs(after: $0, at: $1) }
        feed.setShown(true)
        await feed.settle()
        if isOpen {
            feed.showAll()
            await feed.settleRemake()
        }
        return feed.page
    }

    static func list(_ page: NetworkPage?) throws -> NetworkList {
        guard case let .list(list) = page else { throw NetworkFixtureFailure.otherPage }
        return list
    }

    static func empty(_ page: NetworkPage?) throws -> NetworkEmpty {
        guard case let .empty(empty) = page else { throw NetworkFixtureFailure.otherPage }
        return empty
    }

    static func programs(_ page: NetworkPage?) throws -> NetworkPrograms {
        guard case let .byProgram(programs) = try list(page).card else { throw NetworkFixtureFailure.otherPage }
        #expect(programs.omitted == 0)
        return programs
    }

    static func rows(_ page: NetworkPage?) throws -> [NetworkRow] {
        let ledger = try list(page).ledger
        #expect(ledger.omitted == 0)
        return ledger.rows
    }

    /// A row as a person reads it, cell by cell, in the card's order.
    nonisolated static func cells(_ row: NetworkRow) -> String {
        [row.group.title, service(row), row.users.spoken, row.data.text, row.firstSeen, row.statusText]
            .joined(separator: " | ")
    }

    /// The Service column's words of a row, which tell the sample day's rows apart.
    nonisolated static func service(_ row: NetworkRow) -> String {
        [row.title, row.detail].compactMap { NetworkRowMappingTests.drawn($0) }.joined(separator: " / ")
    }

    // MARK: Books made up

    nonisolated static func book(
        midnight: Date = midnight, erased: Date? = nil, edition: UInt64 = 1
    ) -> LedgerBook {
        LedgerBook(midnight: midnight, erased: erased, edition: edition)
    }

    /// A connection of the sample day to GitHub, each time another one, `after` some seconds from midnight. It carried
    /// 100 bytes out and 900 in.
    static func connection(after seconds: Double, to site: Site = .gitHub) throws -> BurstGrouper.Input {
        let record = try #require(site.records().first)
        return try connection(like: record, to: record.destination, after: seconds)
    }

    /// A connection to each of so many services, a second apart from midnight.
    static func crowd(_ count: Int) throws -> [BurstGrouper.Input] {
        let record = try #require(Site.gitHub.records().first)
        return try (0 ..< count).map { number in
            let name = ServiceName(validated: ObservedString("Service \(number)"))
            let destination = try Destination(
                naming: .service(ServiceKey("service-\(number)"), name: name, host: .unknown(.notReported)),
                claim: nil, category: record.destination.category, ownerKnown: false
            )
            return try connection(like: record, to: destination, after: Double(number))
        }
    }

    private static func connection(
        like record: ConnectionActivity, to destination: Destination, after seconds: Double
    ) throws -> BurstGrouper.Input {
        let time = midnight.addingTimeInterval(seconds)
        return try .connection(ConnectionActivity(
            id: ConnectionID(rawValue: UUID()), subject: record.subject, tool: record.tool,
            destination: destination, remote: record.remote, direction: record.direction,
            bytes: .known(ByteCounts(sent: 100, received: 900)), firstSeen: time,
            firstSeenIsStart: record.firstSeenIsStart, lastSeen: time.addingTimeInterval(1),
            end: ConnectionEnd(time: time.addingTimeInterval(1), isExact: true), firstContact: record.firstContact,
            verdict: record.verdict, reason: record.reason, hold: nil, coverage: record.coverage,
            interval: record.interval
        ))
    }

    /// Three services of the sample day, each of another group.
    enum Site: String {
        case gitHub = "github"
        case npm
        case anthropic

        @MainActor
        func records() throws -> [ConnectionActivity] {
            try ActivityDemoTests.activity().inputs(through: NetworkDay.now).compactMap { input in
                guard case let .connection(record) = input, record.coverage.existence == .exact,
                      case let .service(key, _, _) = record.destination.naming, key.rawValue == rawValue
                else { return nil }
                return record
            }
        }
    }

    /// What a page says of a service's amount, or `nil` when it lists none of that name.
    static func amount(_ name: String, in page: NetworkPage?) throws -> String? {
        try rows(page).first { NetworkRowMappingTests.drawn($0.title) == name }?.data.text
    }
}

extension DemoDayTelling {
    /// The connections of what it tells, which are all these tests need of it.
    func inputs(after position: LedgerPosition?, at moment: Date) -> LedgerInputs {
        tell(from: position, at: moment).inputs
    }
}

extension NetworkList {
    /// The rows of a day shown by place, and none for one shown by program.
    var ledger: NetworkLedger {
        guard case let .byPlace(ledger) = card else { return NetworkLedger(rows: []) }
        return ledger
    }
}

/// What a test that reads one kind of page throws for another.
enum NetworkFixtureFailure: Error {
    case otherPage
}

/// A source whose answers a test writes out, one for each time it is asked, the last of them again and again, each
/// read up to the moment it is asked for. It notes the positions it was asked with, and holds the calls a test names at
/// a gate, whatever they are told.
final class ScriptedLedger: Sendable {
    typealias Answer = @Sendable (LedgerPosition?) -> LedgerInputs

    let gate = Gate()
    let stopped = Counter()
    private let held: Set<Int>
    private let answers: [Answer]
    private let asked = Mutex<[LedgerPosition?]>([])

    init(holding held: Set<Int> = [], _ answers: [Answer]) {
        self.held = held
        self.answers = answers
    }

    /// The marks it was asked with, in order: `nil` where it was asked for a book from its start.
    var marks: [UInt64?] {
        asked.withLock { $0.map { $0?.mark } }
    }

    @Sendable
    func inputs(after position: LedgerPosition?, at moment: Date) async -> LedgerInputs {
        let call = asked.withLock { asked in
            asked.append(position)
            return asked.count
        }
        if held.contains(call) {
            await withTaskCancellationHandler {
                await gate.pass()
            } onCancel: {
                stopped.add()
            }
        }
        return answers[min(call, answers.count) - 1](position).read(through: moment)
    }
}

extension NetworkFeed {
    /// Returns once the last read asked for has finished, or been dropped and answered.
    func settle() async {
        var waited: Task<Void, Never>?
        while let reading, reading != waited, !Task.isCancelled {
            waited = reading
            await Self.end(of: reading)
        }
    }

    /// Returns once the limit of the last read asked for has passed and been acted on, or was called off.
    func settleLimit() async {
        await Self.end(of: limit)
    }

    /// Returns once the last page asked for from the ledger held was made and come to, or called off.
    func settleRemake() async {
        await Self.end(of: remaking)
    }

    /// Waits for a task, or until the test that waits is cancelled, as its suite's limit does. Waiting for the task's
    /// `value` would go on past that: a test whose source is never let through would hang the run and not fail.
    private static func end(of task: Task<Void, Never>?) async {
        guard let task else { return }
        let (stream, ended) = AsyncStream<Void>.makeStream()
        Task {
            await task.value
            ended.finish()
        }
        for await _ in stream {}
    }
}

extension LedgerInputs {
    /// What a book gained since the position a source was asked with, or the book from its start when it was asked with
    /// none. The source sees every process.
    static func onward(
        _ position: LedgerPosition?, in book: LedgerBook = NetworkDay.book(), mark: UInt64,
        _ inputs: [BurstGrouper.Input], coverage: Coverage? = .exact, hasMore: Bool = false
    ) -> LedgerInputs {
        guard let position else {
            return LedgerInputs(
                book: book, mark: mark, inputs: inputs, coverage: coverage, hasMore: hasMore, isOwnProcessesOnly: false
            )
        }
        return LedgerInputs(
            after: position, mark: mark, inputs: inputs, coverage: coverage, hasMore: hasMore, isOwnProcessesOnly: false
        )
    }

    /// The same, ending as every source's do: with how far the connections were read.
    func read(through moment: Date) -> LedgerInputs {
        let mark = BurstGrouper.Input.watermark(
            Watermark(connections: .known(moment), processes: .known(moment), now: moment)
        )
        guard let follows else {
            return LedgerInputs(
                book: position.book, mark: position.mark, inputs: inputs + [mark], coverage: coverage,
                hasMore: hasMore, isOwnProcessesOnly: isOwnProcessesOnly
            )
        }
        return LedgerInputs(
            after: follows, mark: position.mark, inputs: inputs + [mark], coverage: coverage, hasMore: hasMore,
            isOwnProcessesOnly: isOwnProcessesOnly
        )
    }
}
