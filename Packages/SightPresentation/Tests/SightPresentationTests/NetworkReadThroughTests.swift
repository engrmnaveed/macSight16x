// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// What the page says when its source is behind, or has stopped: the day is held against the moment it was asked for,
/// and never reads as a whole one (views.md §15.1, §15.5).
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct NetworkReadThroughTests {
    static let nothingSeen = "Sight has seen nothing go online today."
    static let notRead = "Sight hasn't read the latest connections, so some may not be counted."

    /// The line of a day read through a time.
    static func through(_ time: String) -> String {
        "Sight has read connections only through \(time), so any made since then may not be counted."
    }

    /// A source that has read its connections through the same moment whenever it is asked, or has never read any.
    static func source(
        _ inputs: [BurstGrouper.Input], through: Date?
    ) -> @Sendable (LedgerPosition?, Date) -> LedgerInputs {
        { position, _ in
            let given = LedgerInputs.onward(position, mark: 1, position == nil ? inputs : [])
            return through.map(given.read) ?? given
        }
    }

    static func page(_ inputs: [BurstGrouper.Input], through: Date?) async throws -> NetworkPage {
        let source = source(inputs, through: through)
        return try await LedgerKeeperTests.read(NetworkDay.keeper { source($0, $1) }).page
    }

    // MARK: The three days of the review, at 10:02

    @Test func `a day read through its first minute alone is not said to have nothing yet`() async throws {
        #expect(try await NetworkDay.empty(Self.page([], through: NetworkDay.at(0, 1)))
            == NetworkEmpty(title: Self.nothingSeen, notes: [Self.through("00:01")]))
    }

    @Test func `nor is one that was never read`() async throws {
        #expect(try await NetworkDay.empty(Self.page([], through: nil))
            == NetworkEmpty(title: Self.nothingSeen, notes: [Self.notRead]))
    }

    @Test func `a day read two hours less far says so, and its amounts are at least`() async throws {
        let page = try await Self.page([NetworkDay.connection(after: 60)], through: NetworkDay.at(8, 0))
        #expect(try NetworkDayPageTests.sentences(page)
            == ["Sight saw this Mac talk to 1 service today.", Self.through("08:00")])
        #expect(try NetworkDay.list(page).closing == nil)
        #expect(try NetworkDay.amount("GitHub", in: page) == "At least 1.0 KB")
    }

    // MARK: A source that stops, and one that catches up

    /// Asked again and again, a source that has stopped has nothing more to tell. The page tells it by its own clock.
    ///
    /// The view waits a minute and then asks, so its reads are always a little more than a minute apart, as here. A
    /// source read through the last of them, with nothing wrong, is whole at the next.
    @Test func `a source that stopped is behind two reads later, and whole once it has caught up`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let through = Mutex(NetworkDay.now)
        let clock = ActivityFeedTests.Clock(NetworkDay.now)
        let feed = NetworkDay.feed(clock: clock) { position, _ in
            LedgerInputs.onward(position, mark: 1, position == nil ? [input] : [])
                .read(through: through.withLock { $0 })
        }
        feed.setShown(true)
        await feed.settle()
        var amounts = try [NetworkDay.amount("GitHub", in: feed.page)]
        var notes = try [NetworkDay.list(feed.page).notes]
        for read in 1 ... 3 {
            let moment = NetworkDay.now.addingTimeInterval(Double(read) * 60.5)
            clock.set(moment)
            if read == 3 {
                through.withLock { $0 = moment }
            }
            feed.refresh()
            await feed.settle()
            try amounts.append(NetworkDay.amount("GitHub", in: feed.page))
            try notes.append(NetworkDay.list(feed.page).notes)
        }
        #expect(amounts == ["1.0 KB", "1.0 KB", "At least 1.0 KB", "1.0 KB"])
        #expect(notes == [[], [], [Self.through("10:02")], []])
    }

    /// "Show all" makes the page again from the ledger held, and asks for nothing: it speaks of the moment of the read.
    @Test func `the page made again after Show all says what the read said`() async throws {
        let inputs = try NetworkDay.crowd(20)
        for (through, note) in [(NetworkDay.at(8, 0), Self.through("08:00")), (NetworkDay.now, nil)] {
            let source = Self.source(inputs, through: through)
            let keeper = NetworkDay.keeper { source($0, $1) }
            let folded = try await NetworkDay.list(LedgerKeeperTests.read(keeper).page)
            let open = try await NetworkDay.list(#require(keeper.page(isOpen: true)).page)
            #expect(folded.notes == [note].compactMap(\.self) && open.notes == folded.notes)
            #expect(open.headline == folded.headline && open.ledger.rows.count == 20)
        }
    }

    /// Demo mode's source has read its streams through whatever moment it is asked for, so nothing of the sample day is
    /// ever unread.
    @Test func `the sample day is never behind`() async throws {
        for moment in [NetworkDay.at(0, 5), NetworkDay.at(3, 10), NetworkDay.at(8, 40), NetworkDay.now] {
            let notes: [String] = switch try await NetworkDay.page(at: moment) {
            case let .list(list): list.notes
            case let .empty(empty): empty.notes
            default: ["no day"]
            }
            #expect(!notes.contains { $0.contains("Sight has read") || $0.contains("hasn't read") }, "\(notes)")
        }
    }
}
