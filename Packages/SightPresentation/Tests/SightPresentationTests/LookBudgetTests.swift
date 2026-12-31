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

    @Test func `a second connection in a closed burst adds no group and earlier records cost only time`() async throws {
        let subject = try NetworkProgramsTests.subject("Example")
        let old = try Day.seen(1, by: subject, from: Day.at(9, 43), until: Day.at(9, 49))
        let first = try Day.seen(1, by: subject, from: Day.at(9, 50), until: Day.at(9, 51))
        let second = try Day.seen(1, by: subject, from: Day.at(9, 51), until: Day.at(9, 52))
        let other = try Day.seen(2, by: subject, from: Day.at(9, 51), until: Day.at(9, 52))
        func measured(_ inputs: [BurstGrouper.Input]) async throws -> LookBudget.Used {
            let feed = try Day.feed(seenBy: .sampler)
            let source = DaySource.changes(coverage: .looks) {
                inputs + [.watermark(DemoActivity.watermark(at: $0))]
            }
            let told = try await Day.newest(feed, lastLook: NowSinceLookTests.look, since: source)
            #expect(told.lines?.entries.count == 1 && told.lines?.unavailable == nil)
            return try #require(await feed.wording?.allowance?.budget.measured)
        }
        let one = try await measured([first])
        let missed = try #require(StreamGap(
            stream: .connections, from: Day.at(8, 20), to: Day.at(9, 43), reason: .known(.fellBehind)
        ))
        let earlier = try await measured([.gap(missed), old, first])
        let joined = try await measured([first, second])
        let separate = try await measured([first, other])
        #expect(earlier.inputs == one.inputs && earlier.bytes == one.bytes)
        #expect(joined.inputs == one.inputs + 1 && joined.bytes == one.bytes)
        #expect(separate.inputs == joined.inputs && separate.bytes > joined.bytes)
    }

    @Test func `the ordinary ten hour day gives all five newest lines`() async throws {
        let day = try LookDay(heavy: false)
        let source = day.source
        let feed = ActivityFeed.of(source, context: ActivityDemoTests.context, now: { day.end })
        let answer = try await Day.newest(feed, at: day.end, lastLook: LookedDay.start, since: source)
        let lines = try #require(answer.lines)
        #expect(lines.heading == .sinceYouLooked && lines.entries.count == 5)
        #expect(lines.unavailable == nil)
        #expect(await feed.wording?.allowance?.budget.measured.inputs == 54014)
    }

    @Test(arguments: [true, false])
    func `a limit before the next part leaves no words, and a new look starts clean`(byTime: Bool) async throws {
        let source = try NowStage.sample()
        let last = NowLastLook.controlled(staysAt: NowSinceLookTests.look)
        let stage = NowStage(look: last, source: { source })
        await stage.show()
        #expect(try stage.day().lines?.entries.isEmpty == false)
        if byTime {
            last.budget.use(LookBudget.timeLimit + .milliseconds(1))
        } else {
            #expect(!last.budget.keep(bytes: LookBudget.byteLimit + 1))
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
            (0, LookBudget.inputLimit + offset, 0),
            (0, 4, LookBudget.byteLimit + offset),
        ] {
            let budget = LookBudget()
            budget.use(.milliseconds(seconds / 2))
            #expect(budget.take(inputs: inputs / 2, source: bytes / 2))
            budget.use(.milliseconds(seconds - seconds / 2))
            let allowed = budget.take(inputs: inputs - inputs / 2, source: bytes / 2)
                && budget.keep(bytes: bytes - bytes / 2)
            #expect(allowed == (offset < 0))
            #expect(budget.exhausted == (offset >= 0))
        }
    }

    @Test(arguments: [-1, 0, 1])
    func `a busy day never gives half a sum or advances a missed look`(offset: Int) async throws {
        let look = NowLastLook.controlled()
        look.showed(connectionsReadThrough: .known(NowSinceLookTests.look), at: AgentsDay.now)
        look.ended()
        #expect(look.budget.take(inputs: LookBudget.inputLimit - 4 + offset))
        let (whole, calls) = try (NowStage.sample(), Counter())
        let seen = try NetworkProgramsTests.connection(by: NetworkProgramsTests.subject("Example"))
        let since = DaySource.telling { position, moment in
            calls.add()
            let mark = BurstGrouper.Input.watermark(DemoActivity.watermark(at: moment))
            let inputs = position == nil ? [seen, mark] : [mark, mark]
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
        let seen = try (0 ..< 5500).map { number in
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
