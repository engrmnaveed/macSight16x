// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// A day of many lines whose source goes over to another book (views.md §13.14), as the store does when a browser is
/// named and at an erase: what an hour was called, which row a shared line is and how the day is told are the book's,
/// however many changes the new one has.
extension ActivityHourFeedTests {
    /// Twelve hours of looks at the programs of some places of `LookedDay.names`: three connections of each in every
    /// hour, so that a program is one shared line there.
    private static func inputs(of programs: some Sequence<Int>) throws -> [BurstGrouper.Input] {
        let subjects = try LookedDay().subjects
        var inputs = LookedDay.looks
        for minute in stride(from: 0.0, to: 720, by: 20) {
            for place in programs {
                let first = minute + Double(place) / 60
                let host = UInt8(place * 2 + Int(minute / 20) % 2 + 1)
                try inputs.append(LookedDay.connection(
                    ConnectionID(rawValue: UUID()), of: subjects[place], to: host, seen: first ... first + 0.5,
                    isOver: true
                ))
            }
        }
        return inputs
    }

    /// A feed that is told the first book at its first read, and after `change` the second, each read up to noon.
    private static func feed(
        _ first: [BurstGrouper.Input], then second: [BurstGrouper.Input], in book: LedgerBook, change: Flag
    ) -> ActivityFeed {
        let source = DaySource.telling(coverage: .looks) { position, moment in
            let (book, inputs) = change.isSet ? (book, second) : (NetworkDay.book(), first)
            let from = position.flatMap { $0.book == book ? $0 : nil }
            return DayTelling(
                inputs: LedgerInputs(
                    of: book, after: from, mark: UInt64(inputs.count),
                    inputs: (from == nil ? inputs : []) + [.watermark(DemoActivity.watermark(at: moment))], .looks
                ),
                begun: [],
                coverage: .looks
            )
        }
        return Sampled.feed(source, Clock(LookedDay.moment(720)))
    }

    /// The names of an hour, as its closed header says them.
    private static func names(_ timeline: ActivityTimeline) -> Set<String> {
        Set(timeline.programs.values.map(\.spoken))
    }

    /// As many changes as before, more and fewer: the count says nothing of which book it is.
    @Test(arguments: [18, 20, 25])
    func `another book has its own hours, names and rows`(programs: Int) async throws {
        // The first three programs are agents, which an hour names first.
        let (first, second) = try (Self.inputs(of: 0 ..< 20), Self.inputs(of: 3 ..< 3 + programs))
        #expect((first.count == second.count) == (programs == 20))
        let change = Flag()
        let feed = Self.feed(first, then: second, in: NetworkDay.book(edition: 2), change: change)
        let before = try await Sampled.read(feed)
        #expect(before.lines.count == 12 * 20 && Self.names(before) == ["Claude Code, Codex, Cursor, and 17 more"])
        change.set()
        let after = try await Sampled.read(feed)
        #expect(after.lines.count == 12 * programs && after.programs.count == 12)
        let more = ", and \(programs - 3) more"
        #expect(Self.names(after).allSatisfy { !$0.contains("Claude Code") && $0.hasSuffix(more) })
        let rows = Set(after.lines.map(\.rowID))
        #expect(rows.count == after.lines.count && rows.isDisjoint(with: before.lines.map(\.rowID)))
        #expect(Set(after.lines.map(\.id)).isDisjoint(with: before.lines.map(\.id)))
        // Each line of the new book is the row it was given, for as long as the book is the same.
        #expect(try await Sampled.read(feed).lines.map(\.rowID) == after.lines.map(\.rowID))
    }

    /// The store begins the same day again when a browser is named, which no person did: the page does not change its
    /// form under their eyes. An erase and another day are the person's doing or midnight's, and the page begins anew.
    @Test func `a day begun again keeps its form, and another day chooses its own`() async throws {
        let (long, short) = try (Self.inputs(of: 0 ..< 20), Self.inputs(of: 3 ..< 8))
        for (book, hours) in [
            (NetworkDay.book(edition: 2), 12),
            (NetworkDay.book(erased: NetworkDay.midnight.addingTimeInterval(1)), 0),
        ] {
            let change = Flag()
            let feed = Self.feed(long, then: short, in: book, change: change)
            #expect(try await Self.groups(Sampled.read(feed)).count { $0.hour != nil } == 12)
            change.set()
            let after = try await Sampled.read(feed)
            #expect(after.lines.count == 12 * 5)
            #expect(Self.groups(after).count { $0.hour != nil } == hours, "\(book)")
        }
    }

    /// Told that the day began again, the feed holds nothing of how the one before was told either.
    @Test func `after an erase the page's form is chosen anew`() async throws {
        let (long, short) = try (Self.inputs(of: 0 ..< 20), Self.inputs(of: 3 ..< 8))
        let change = Flag()
        let feed = Self.feed(long, then: short, in: NetworkDay.book(edition: 2), change: change)
        #expect(try await Self.groups(Sampled.read(feed)).count { $0.hour != nil } == 12)
        change.set()
        feed.dayBeganAgain()
        #expect(feed.page == nil)
        #expect(try await Self.groups(Sampled.read(feed)).allSatisfy { $0.hour == nil })
    }

    /// What an hour was called and which rows its shared lines were go from memory at the erase, and not at a later
    /// read: a page that is hidden may have none for hours.
    @Test func `after an erase nothing of the hours is held`() async throws {
        let feed = try Self.feed(Self.inputs(of: 0 ..< 20), then: [], in: NetworkDay.book(edition: 2), change: Flag())
        #expect(try await Self.names(Sampled.read(feed)).count == 1)
        feed.setShown(false)
        let wording = try #require(feed.wording)
        #expect(await !wording.keepsNothing)
        feed.dayBeganAgain()
        await feed.beginning?.value
        #expect(await wording.keepsNothing)
    }
}
