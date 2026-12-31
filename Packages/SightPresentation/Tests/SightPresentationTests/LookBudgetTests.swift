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
struct LookBudgetTests {
    typealias Day = NowActivityTests

    @Test(arguments: [true, false])
    func `a limit before the next part leaves no words, and a new look starts clean`(byTime: Bool) async throws {
        let source = try NowStage.sample()
        let last = NowLastLook(staysAt: NowSinceLookTests.look)
        let stage = NowStage(look: last, source: { source })
        await stage.show()
        #expect(try stage.day().lines?.entries.isEmpty == false)
        if byTime {
            last.budget.use(.seconds(10))
        } else {
            #expect(!last.budget.take(inputs: 1, bytes: 2 * 1024 * 1024))
        }
        await stage.turn(at: 60)
        let lines = try #require(stage.day().lines)
        #expect(lines.entries.isEmpty && lines.unavailable != nil)
        #expect(await source.activity.wording?.sinceLook == nil)
        stage.feed.dayBeganAgain()
        await stage.settle()
        #expect(try stage.day().lines?.entries.isEmpty == false)
        #expect(try stage.day().lines?.unavailable == nil)
        stage.feed.close()
    }

    @Test(arguments: [-1, 0, 1])
    func `the first limit ends the look across attempts`(offset: Int) {
        for (seconds, inputs, bytes) in [
            (10000 + offset, 4, 0),
            (0, 2000 + offset, 0),
            (0, 4, 2 * 1024 * 1024 + offset),
        ] {
            let budget = LookBudget()
            budget.use(.milliseconds(seconds / 2))
            #expect(budget.take(inputs: inputs / 2, bytes: bytes / 2))
            budget.use(.milliseconds(seconds - seconds / 2))
            let allowed = budget.take(inputs: inputs - inputs / 2, bytes: bytes - bytes / 2)
            #expect(allowed == (offset < 0))
            #expect(budget.exhausted == (offset >= 0))
        }
    }

    @Test(arguments: [-1, 0, 1])
    func `a busy day never gives half a sum or advances a missed look`(offset: Int) async throws {
        let look = NowLastLook()
        look.showed(connectionsReadThrough: .known(NowSinceLookTests.look), at: AgentsDay.now)
        look.ended()
        let (whole, calls) = try (NowStage.sample(), Counter())
        let seen = try NetworkProgramsTests.connection(by: NetworkProgramsTests.subject("Example"))
        let since = DaySource.telling { position, moment in
            calls.add()
            let mark = BurstGrouper.Input.watermark(DemoActivity.watermark(at: moment))
            let inputs = position == nil ? [seen] + Array(repeating: mark, count: 1997 + offset) : [mark, mark]
            return DayTelling(
                inputs: LedgerInputs(of: NetworkDay.book(), after: position, mark: 1, inputs: inputs, .looks),
                begun: [], coverage: .looks
            )
        }
        let source = NowFeed.Source(whole.agents, activity: whole.activity, sinceLook: since, context: whole.context)
        let stage = NowStage(look: look, source: { source })
        await stage.show()
        let first = try #require(stage.day().lines)
        #expect(first.unavailable == nil)
        await stage.turn(at: 60)
        let lines = try #require(stage.day().lines)
        #expect((lines.unavailable == nil) == (offset < 0))
        #expect(try !stage.day().actors.rows.isEmpty)
        stage.feed.close()
        if offset < 0 {
            #expect(look.moment != NowSinceLookTests.look)
        } else {
            #expect(lines.entries.isEmpty)
            #expect(lines.unavailable == "Sight saw too much activity to sum up here.")
            #expect(look.moment == NowSinceLookTests.look)
            let count = calls.value
            let next = NowStage(look: look, source: { source })
            await next.show()
            #expect(calls.value == count)
            #expect(try next.day().lines?.unavailable == lines.unavailable)
            next.feed.close()
        }
    }

    @Test func `a busy set of maximum length names exhausts the extra book only`() async throws {
        let seen = try (0 ..< 96).map { number in
            let name = String(number) + String(repeating: "a", count: ObservedString.byteLimit)
            return try NetworkProgramsTests.connection(by: NetworkProgramsTests.subject(name))
        }
        let feed = try Day.feed(seenBy: .sampler)
        let read = try await Day.newest(feed, lastLook: NowSinceLookTests.look, since: .changes { _ in seen })
        #expect(read.lines?.unavailable != nil)
        #expect(read.connectionsReadThrough == .unknown(.notReported))
        #expect(await feed.wording?.sinceLook == nil)
        let next = try await Day.newest(feed, lastLook: Day.at(9, 48))
        #expect(next.lines?.unavailable == nil && next.lines?.entries.isEmpty == false)
    }
}
