// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

@Suite(.hangCeiling)
@MainActor
struct BrowserDayTests {
    typealias Programs = NetworkProgramsTests

    @Test func `a visible timeline rewords the same completed book when Now identifies a browser`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        let plain = try ActivityBrowserSessionTests.source(of: agent, saying: [])
        let hidden = try ActivityBrowserSessionTests.source(of: agent, saying: [session])
        let asks = NowSinceLookTests.Asks()
        let feed = NowSinceLookTests.feed(NowSinceLookTests.noted(plain, asks))
        let first = try await ActivitySampledDayTests.read(feed)
        #expect(first.lines.first?.spoken.contains("203.0.113.1") == true)
        let asked = await asks.from.count
        let now = try await NowActivityTests.newest(feed, lastLook: NowSinceLookTests.look, since: hidden)
        #expect(now.lines?.entries.compactMap(\.line?.spoken) == ["Claude Code was online."])
        #expect(feed.page == nil)
        await feed.settle()
        #expect(try ActivityFeedAgainTests.spoken(feed) == ["Claude Code was online."])
        #expect(await asks.from.count == asked + 1)
    }

    @Test func `a hidden timeline cannot repeat a place that Now has learned to leave out`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        let plain = try ActivityBrowserSessionTests.source(of: agent, saying: [])
        let hidden = try ActivityBrowserSessionTests.source(of: agent, saying: [session])
        let feed = NowSinceLookTests.feed(plain)
        let before = try await ActivityBrowserSessionTests.opened(feed, at: .glance)
        #expect(ActivityBrowserSessionTests.namesPlace(before))
        let now = try await NowActivityTests.newest(feed, lastLook: NowSinceLookTests.look, since: hidden)
        #expect(now.lines?.entries.compactMap(\.line?.spoken) == ["Claude Code was online."])
        #expect(feed.page == nil)
        let after = try await ActivityBrowserSessionTests.opened(feed, at: .detail)
        #expect(!ActivityBrowserSessionTests.namesPlace(after))
    }

    @Test(arguments: [true, false])
    func `only places of other sessions count on Network, even after the first telling`(fromStart: Bool) async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        let other = try Subject(
            id: agent.id, session: SessionID(rawValue: UUID()), kind: .agent, name: agent.name, basis: agent.basis
        )
        let inputs = try [
            Programs.connection(by: agent),
            Programs.connection(by: agent, to: Programs.port(80)),
            Programs.connection(by: agent, to: Programs.address(2), isOpen: true),
            Programs.connection(by: other, to: Programs.address(2)),
            Programs.connection(by: other, to: Programs.address(3)),
        ]
        let calls = NowSinceLookTests.Asks()
        let source = DaySource.telling(coverage: .looks) { position, moment in
            await calls.note(position)
            let turn = await calls.from.count
            let browsers: Set<SessionID> = fromStart || turn == 2 ? [session] : []
            return DayTelling(
                inputs: LedgerInputs(
                    of: NetworkDay.book(), after: position, mark: 1,
                    inputs: (position == nil ? inputs : []) + [.watermark(DemoActivity.watermark(at: moment))], .looks
                ),
                begun: [], sessions: DaySessions(browsers: browsers), coverage: .looks, closed: nil, unreadable: 0
            )
        }
        let feed = NetworkDay.feed(of: source)
        feed.setShown(true)
        await feed.settle()
        if !fromStart {
            let first = try NetworkDay.list(feed.page)
            #expect(first.headline?.contains("3 different addresses") == true)
            #expect(try NetworkDay.programs(feed.page).thisMac != nil)
            feed.refresh()
            await feed.settle()
            #expect(await calls.fromStart == [true, false, true])
        }
        for _ in 0 ..< 2 {
            let list = try NetworkDay.list(feed.page)
            let programs = try NetworkDay.programs(feed.page)
            #expect(programs.thisMac == nil)
            #expect(list.headline?.contains("2 different addresses") == true)
            let row = try #require(programs.rows.first)
            #expect(programs.rows.count == 1)
            #expect(Set(row.lines.map(\.text.spoken)) == ["203.0.113.2", "203.0.113.3"])
            for open in [true, false] {
                #expect(!NetworkSpoken.program(row, isOpen: open).label.contains("203.0.113.1"))
            }
            feed.refresh()
            await feed.settle()
        }
    }

    @Test func `a session learned while Now waits changes both readings, details and speech`() async throws {
        let agent = try LookedDay.subject("Claude Code", isAgent: true)
        let session = try #require(agent.session)
        let plain = try ActivityBrowserSessionTests.source(of: agent, saying: [])
        let hidden = try ActivityBrowserSessionTests.source(of: agent, saying: [session])
        let source = DaySource.telling { position, moment in
            try await (position == nil ? plain : hidden).tell(from: position, at: moment)
        }
        let feed = NowSinceLookTests.feed(source)
        let wording = try #require(feed.wording)
        let since = DaySource.telling { position, moment in
            // Advance Activity during the suspended read without waiting for a turn on the main actor.
            let current = await wording.read(at: moment, depth: .glance)
            guard case let .timeline(timeline) = current?.page else {
                Issue.record("Activity lost its timeline")
                throw CancellationError()
            }
            #expect(timeline.lines.map(\.spoken) == ["Claude Code was online."])
            return try await plain.tell(from: position, at: moment)
        }
        let now = try await NowActivityTests.newest(feed, lastLook: NowSinceLookTests.look, since: since)
        #expect(now.lines?.unavailable == nil)
        #expect(now.lines?.entries.compactMap(\.line?.spoken) == ["Claude Code was online."])
        let details = try await ActivityBrowserSessionTests.opened(feed, at: .detail)
        #expect(!ActivityBrowserSessionTests.namesPlace(details))
    }
}
