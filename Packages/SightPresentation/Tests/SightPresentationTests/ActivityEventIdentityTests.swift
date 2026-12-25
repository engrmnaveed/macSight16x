// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// Every event that is not a connection has an identity of its own, though a source gives the same event twice (two
/// processes of one agent reading the same file at the same instant): two events are two rows, each selected alone, and
/// the keys move through both (views.md §13.12; the review's finding F1). An event's identity follows what it is, not
/// where the source listed it.
@Suite(.hangCeiling)
@MainActor
struct ActivityEventIdentityTests {
    typealias Demo = ActivityDemoTests

    /// A feed over the sample day whose source gives the starts and the reads that `give` makes of the day's own.
    static func feed(
        starts give: @escaping @Sendable ([SessionStart]) -> [SessionStart] = { $0 },
        reads: @escaping @Sendable ([SensitiveRead]) -> [SensitiveRead] = { $0 }
    ) throws -> ActivityFeed {
        let activity = try Demo.activity()
        let moment = Demo.scenario.now
        return ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { give(activity.sessionStarts(through: $0)) },
                sensitiveReads: { reads(activity.sensitiveReads(through: $0)) }
            ),
            context: Demo.context,
            now: { moment }
        )
    }

    static func rows(_ feed: ActivityFeed) async throws -> [ActivityTableRow] {
        let timeline = try await ActivityEventRowFeedTests.table(feed)
        return timeline.rows.filter { !$0.isConnection }
    }

    /// A read of another thing by the same agent at the same instant as the day's read.
    nonisolated static func another(_ read: SensitiveRead, _ thing: SensitiveThing) -> SensitiveRead {
        SensitiveRead(subject: read.subject, thing: thing, time: read.time)
    }

    // MARK: Twins

    @Test func `the same read twice is two events with two identities`() async throws {
        let feed = try Self.feed(reads: { $0 + $0 })
        let timeline = try await ActivityEventRowFeedTests.table(feed)
        let reads = timeline.rows.filter { $0.what.spoken == "Read your AWS credentials file" }
        #expect(reads.count == 2, "two reads are two events: neither is dropped")
        #expect(Set(reads.map(\.id)).count == 2)
        #expect(Set(timeline.rows.map(\.id)).count == timeline.rows.count, "every row has an identity of its own")
    }

    @Test func `the same start twice is two events with two identities`() async throws {
        let feed = try Self.feed(starts: { $0 + $0 })
        let timeline = try await ActivityEventRowFeedTests.table(feed)
        let starts = timeline.rows.filter { $0.what.spoken == "Started working in acme-api" }
        #expect(starts.count == 2)
        #expect(Set(starts.map(\.id)).count == 2)
        #expect(Set(timeline.rows.map(\.id)).count == timeline.rows.count)
    }

    /// One row is selected, and Down moves through both twins and on.
    @Test func `of two twins one is selected, and Down moves through both`() async throws {
        let timeline = try await ActivityEventRowFeedTests.table(Self.feed(reads: { $0 + $0 }))
        let twins = timeline.rows.filter { $0.what.spoken == "Read your AWS credentials file" }
        let first = try #require(twins.first).id
        #expect(timeline.rows.filter { $0.id == first }.count == 1, "no other row has the first twin's identity")
        #expect(timeline.selected(first, filter: .all)?.id == first)
        let order = timeline.keyOrder(.all, sort: .newestFirst, showsAmounts: true)
        #expect(order.filter { $0 == first }.count == 1)
        let place = try #require(order.firstIndex(of: first))
        let next = ActivitySelection.moving(.next, from: first, in: order)
        #expect(next != first, "Down moves past a twin")
        #expect(next == order[place + 1])
        var seen: [ActivityLine.Identity] = []
        var selection: ActivityLine.Identity?
        for _ in order {
            selection = ActivitySelection.moving(.next, from: selection, in: order)
            if let selection, seen.last != selection {
                seen.append(selection)
            }
        }
        #expect(seen == order, "Down reaches every row, both twins among them")
    }

    // MARK: What an identity follows

    /// Two reads of different things by one agent at one instant keep their identities when the source lists them in
    /// the other order: a read's key holds the thing read.
    @Test func `an identity follows the thing read, not the place in the source`() async throws {
        let flag = Flag()
        let feed = try Self.feed(reads: { reads in
            let read = reads[0]
            let both = [read, Self.another(read, .sshKey)]
            return flag.isSet ? both.reversed() : both
        })
        let before = try await Self.rows(feed)
        let ids = Dictionary(uniqueKeysWithValues: before.map { ($0.what.spoken, $0.id) })
        #expect(ids["Read your AWS credentials file"] != nil && ids["Read your SSH key"] != nil)
        #expect(ids["Read your AWS credentials file"] != ids["Read your SSH key"])
        flag.set()
        feed.refresh()
        await feed.settle()
        let after = try #require(ActivityTableFeedTests.timeline(feed)).rows.filter { !$0.isConnection }
        for row in after {
            #expect(ids[row.what.spoken] == row.id, "\(row.what.spoken) keeps its identity")
        }
        #expect(feed.eventsWorded == 5, "the swap makes no event again: the day's 4 and the new read, and nothing more")
    }
}
