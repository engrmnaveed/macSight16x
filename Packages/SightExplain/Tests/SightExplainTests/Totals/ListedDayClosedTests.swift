// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A day that came without its past connections (`AgentsReading.closed`): who runs is known all the same, and nothing
/// is said of what any of them was connected to. And when how many run can be counted.
struct ListedDayClosedTests {
    static let read = ListedDayTests.read

    /// The day of `ListedDayTests`' rows, whose connections were given, and why it has none.
    static func reading(
        closed: PastClosed?,
        connections: Observed<Date> = .known(Clock.at(read)),
        processes: Observed<Date> = .known(Clock.at(read)),
        hasUnreadable: Bool = false,
        goingOn: ([OngoingSession]) -> SessionsGoingOn = { SessionsGoingOn(all: $0, at: Clock.at(read)) }
    ) throws -> AgentsReading {
        let made = try ListedDayTests.rows.map(ListedRunTests.session)
        var ledger = ActorsLedger(dayStart: Clock.start)
        let mark = Watermark(connections: connections, processes: processes, now: Clock.at(read))
        try ledger.apply(made.flatMap(\.1) + [Marks.gap(200, 300), .watermark(mark)], treatedAsBrowsers: [])
        ledger.hasUnreadable = hasUnreadable
        return AgentsReading(
            ledger: ledger, connectionsCountedSince: AgentsReading.countedAllAlong,
            connections: AgentsReading.knowsAll, closed: closed, sessions: goingOn(made.map(\.0)),
            recognizesBots: true
        )
    }

    static let reasons: [PastClosed] = [
        .clearing, .noRoom(needed: nil), .noRoom(needed: 12_000_000_000), .clearingFailed, .notReadable, .notOpened,
    ]

    /// Its reader was given the day's connections before it was closed, and they are not said either.
    @Test(arguments: reasons)
    func `who runs is listed, and nothing of any connection`(_ why: PastClosed) throws {
        let open = try ListedDay(Self.reading(closed: nil), at: Clock.at(Self.read))
        #expect(open.today.actors.count == 3 && open.closed == nil)
        let reading = try Self.reading(closed: why, hasUnreadable: true)
        #expect(reading.ledger.heldRecords == 0)
        let day = ListedDay(reading, at: Clock.at(Self.read))
        #expect(day.closed == why && day.today.actors.isEmpty && !day.today.hasUnreadable)
        let names = day.runs.compactMap { listed -> String? in
            guard case let .observed(name) = listed.run.subject.name else { return nil }
            return name.untrusted
        }
        #expect(names.sorted() == ["bot", "busy", "quiet"] && open.runs.count == 3)
        #expect(day.runs.allSatisfy { $0.group == .running || $0.group == .bots })
        #expect(day.today.watermark?.processes == .known(Clock.at(Self.read)))
    }

    /// Nothing says how far its connections were read, and none is said to be missing for that.
    @Test func `it is not behind, and is current by its processes alone`() throws {
        func day(_ processes: Observed<Date>, at moment: Double) throws -> ListedDay {
            try ListedDay(Self.reading(closed: .clearing, processes: processes), at: Clock.at(moment))
        }
        let read = Observed.known(Clock.at(Self.read))
        #expect(try day(read, at: 1120).isCurrent && !day(read, at: 1120).isBehind)
        #expect(try !day(read, at: 1121).isCurrent && !day(read, at: 1121).isBehind)
        #expect(try !day(.unknown(.notReported), at: 1000).isCurrent)
    }

    @Test func `how many run is said where each has a row, and both streams were read up to now`() throws {
        func canBeCounted(
            _ notStored: Int = 0, inOtherAccounts: Int = 0, firstPassEnded: Bool = true, at moment: Double = Self.read
        ) throws -> Bool {
            try ListedDay(Self.reading(closed: nil) { sessions in
                AgentsNotListedTests.goingOn(
                    .known(sessions), notStored: notStored, inOtherAccounts: inOtherAccounts,
                    firstPassEnded: firstPassEnded
                )
            }, at: Clock.at(moment)).canBeCounted
        }
        #expect(try canBeCounted() && canBeCounted(inOtherAccounts: 1))
        #expect(try !canBeCounted(1) && !canBeCounted(firstPassEnded: false) && !canBeCounted(at: 1121))
        let closed = try ListedDay(
            Self.reading(closed: .clearing, connections: .unknown(.notReported)), at: Clock.at(Self.read)
        )
        #expect(closed.canBeCounted)
    }

    // MARK: - The line that says what it lacks

    private static func line(_ reading: AgentsReading, at moment: Double = read) -> String? {
        Sentence.connectionsLacking(ListedDay(reading, at: Clock.at(moment)), context: AgentsWords.context)?.text
    }

    @Test func `a day with all its connections lacks none, and one that is behind says so`() throws {
        #expect(try Self.line(Self.reading(closed: nil)) == nil)
        let never = Observed<Date>.unknown(.notReported)
        let behind = "Sight hasn't read the latest connections, so some may not be counted."
        #expect(try Self.line(Self.reading(closed: nil, connections: never)) == behind)
        let unreadable = "Some of what Sight stored today couldn't be read, "
            + "so there may have been more connections than it shows."
        #expect(try Self.line(Self.reading(closed: nil, hasUnreadable: true)) == unreadable)
        #expect(try Self.line(Self.reading(closed: nil, connections: never, hasUnreadable: true))
            == behind + " " + unreadable)
    }

    /// The words are the ones Activity and Network have in place of their lists.
    @Test(arguments: reasons)
    func `a closed day says why, and nothing more`(_ why: PastClosed) throws {
        let notice = LedgerNotice(why, formatter: AgentsWords.context.formatter)
        let detail = try #require(notice.detail)
        let line = try Self.line(
            Self.reading(closed: why, connections: .unknown(.notReported), hasUnreadable: true), at: 5000
        )
        #expect(line == "\(notice.title.text) \(detail.text)")
    }
}
