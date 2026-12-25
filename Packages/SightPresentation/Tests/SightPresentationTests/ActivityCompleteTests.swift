// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// "That's everything so far today." (views.md §13.8), which is said only of a day in which nothing can have been
/// missed: its source sees every connection as it is made, none of the day was seen at looks, whether or not Sight
/// still looks, no gap in it has begun, and all of it was read.
@Suite(.hangCeiling)
@MainActor
struct ActivityCompleteTests {
    typealias Programs = NetworkProgramsTests

    /// Whether the page of these inputs says it, at each depth that is drawn, with a source that sees each connection
    /// or another. One thing happened on their day, or `events` with the sessions that started.
    static func isComplete(
        _ inputs: [BurstGrouper.Input], by coverage: DayCoverage = .names(.exact), starts: [SessionStart] = [],
        events: Int = 1
    ) async throws -> [Bool] {
        let feed = ActivitySampledDayTests.feed(.changes(
            coverage: coverage, begun: { _ in starts }, { inputs + [.watermark(DemoActivity.watermark(at: $0))] }
        ))
        var said: [Bool] = []
        for depth in [Depth.glance, .detail] {
            let timeline = try await ActivitySampledDayTests.read(feed, depth: depth)
            #expect(timeline.eventCount == events)
            said.append(ActivityState.of(
                .timeline(timeline), depth: depth, filter: .all, calendar: ActivityDemoTests.formatter.calendar
            ).isComplete)
        }
        return said
    }

    /// A connection of a source that sees each one, and is over.
    static func seen() throws -> BurstGrouper.Input {
        try #require(ActivityDemoTests.activity().inputs(through: NetworkDay.now).first { input in
            guard case let .connection(connection) = input else { return false }
            return connection.end != nil && connection.coverage.existence == .exact
        })
    }

    static func looked(until end: Date?) throws -> BurstGrouper.Input {
        try .lookedOnly(#require(LookedOnly(from: NetworkDay.at(9, 0), to: end, interval: .seconds(5))))
    }

    static func gap(_ stream: StreamKind, from start: Date, to end: Date) throws -> BurstGrouper.Input {
        try .gap(StreamGap(
            stream: stream, gap: #require(ObservationGap(from: start, to: end, reason: .fellBehind))
        ))
    }

    /// A browser's connection and one to a port of this Mac have no address, so nothing under the chips speaks of a
    /// day of looks once Sight looks no more.
    @Test func `a day with any look is never said to be told whole`() async throws {
        let program = try Programs.subject("Arc")
        let places = [Destination.ofBrowser, Programs.port(5432), Programs.address(1)]
        let sampled = try places.map { try Programs.connection(by: program, to: $0) }
        for connection in sampled {
            #expect(try await Self.isComplete([connection]) == [false, false])
            #expect(try await Self.isComplete([Self.looked(until: NetworkDay.at(9, 30)), connection]) == [false, false])
            #expect(try await Self.isComplete([Self.looked(until: nil), connection]) == [false, false])
        }
        #expect(try await Self.isComplete([Self.looked(until: NetworkDay.at(9, 30)), Self.seen()]) == [false, false])
    }

    /// A session can have started and nothing be connected yet. Whether that is everything goes by how the day's source
    /// learns of a connection, which it says itself: one that sees each has missed none, and one that looks may have.
    /// With no source now nothing is watching, whatever one saw earlier.
    @Test func `a day with no connection yet is told whole only by a source that sees each`() async throws {
        let start = try #require(ActivityDemoTests.activity().sessionStarts(through: NetworkDay.now).first)
        #expect(try await Self.isComplete([], starts: [start]) == [true, true])
        #expect(try await Self.isComplete([], by: .looks, starts: [start]) == [false, false])
        #expect(try await Self.isComplete([], by: DayCoverage([]), starts: [start]) == [false, false])
        #expect(try await Self.isComplete([Self.seen()], starts: [start], events: 2) == [true, true])
        #expect(try await Self.isComplete([Self.seen()], by: .looks) == [false, false])
        #expect(try await Self.isComplete([Self.seen()], by: DayCoverage([])) == [false, false])
    }

    /// A gap has its line only once it is over, and has hidden something from its start. One that lies after the page's
    /// moment is there where the clock was set back, and the page then says less too, as Network does.
    @Test func `a gap that has begun is one in which something can have been missed`() async throws {
        let now = NetworkDay.now
        let (before, after) = (now.addingTimeInterval(-60), now.addingTimeInterval(60))
        #expect(try await Self.isComplete([Self.seen()]) == [true, true])
        for from in [before, after] {
            #expect(try await Self.isComplete([Self.gap(.connections, from: from, to: after + 1), Self.seen()])
                == [false, false])
        }
        #expect(try await Self.isComplete([Self.gap(.processes, from: before, to: after), Self.seen()]) == [true, true])
    }
}
