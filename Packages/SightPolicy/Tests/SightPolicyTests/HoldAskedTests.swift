// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// When a hold counts as one the person was asked about: only when the prompt named it for its whole countdown, or they
/// ended it themselves (policy-engine §6). Where they had asked to be asked, anything less ends by Stop.
@Suite("Hold queue: whether anybody was asked")
struct HoldAskedTests {
    /// How far apart three flows were paused, in microseconds. Of a burst the first two holds take up the 60 seconds
    /// between them, so the third has the prompt for twice this long.
    static let apart: [Int64] = [1, 2, 2000, 5_000_000, 14_999_999]

    @Test(arguments: HoldQueueLimitTests.reasons, apart)
    func `a hold that had the prompt for less than its countdown is as one never shown`(
        _ reason: (code: ReasonCode, isAskedFor: Bool), microseconds: Int64
    ) throws {
        var bench = HoldBench()
        bench.hold(bench.flow(to: Fixture.named("a.example")))
        bench.clock.advance(microseconds: microseconds)
        bench.hold(bench.flow(to: Fixture.named("b.example")))
        bench.clock.advance(microseconds: microseconds)
        let third = try bench.wait(bench.flow(Holder.signedApp, reason: reason.code))
        bench.clock.advance(microseconds: 60_000_000 - 2 * microseconds)
        #expect(bench.look().count == 2)
        // It is on the prompt now, and can be answered for what is left of its time.
        #expect(bench.queue.prompt?.hold == third)
        #expect(bench.queue.prompt?.onTimeout == (reason.isAskedFor ? .stop : .pass))
        bench.clock.advance(seconds: 61)
        let end = try #require(bench.look().first)
        #expect(end.hold == third)
        #expect(end.ending == .timedOut(reason.isAskedFor ? .stop : .pass))
        #expect(!end.wasShown)
    }

    /// The hold before it leaves the prompt after 30 seconds, which leaves this one all of its 30, or a microsecond
    /// later.
    @Test(arguments: HoldQueueLimitTests.reasons, [0, 1])
    func `its whole countdown is enough, and a microsecond less is not`(
        _ reason: (code: ReasonCode, isAskedFor: Bool), late: Int64
    ) throws {
        let long = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 40, holdCapSeconds: 60, agentTimeout: .stop, appTimeout: .pass
        )
        var bench = HoldBench(settings: long)
        let before = try bench.wait(bench.flow())
        bench.queue.settings = .standard
        bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        bench.clock.advance(microseconds: 30_000_000 + late)
        bench.allowOnce(all: before)
        let stops = late > 0 && reason.isAskedFor
        #expect(bench.queue.prompt?.onTimeout == (stops ? .stop : .pass))
        bench.clock.advance(seconds: 30)
        let end = try #require(bench.look().first)
        #expect(end.ending == .timedOut(stops ? .stop : .pass))
        #expect(end.wasShown == (late == 0))
    }

    @Test(arguments: HoldQueueLimitTests.reasons)
    func `a hold the app went away from was not asked about, however long it had been shown`(
        _ reason: (code: ReasonCode, isAskedFor: Bool)
    ) throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        bench.clock.advance(microseconds: 29_999_999)
        let end = try #require(bench.setSight(.noApp).first)
        #expect(end.ending == .noApp(reason.isAskedFor ? .stop : .pass))
        #expect(!end.wasShown)
    }

    /// Even one that was not named itself: the prompt they answered had listed it.
    @Test func `what the person ended is never said to have gone unasked`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.session(1)))
        bench.hold(bench.flow(Holder.session(2)))
        #expect(bench.answer(named, .keepStopped).ends.map(\.wasShown) == [true, true])
        bench.hold(bench.flow(Holder.session(3)))
        bench.hold(bench.flow(Holder.session(3), to: Fixture.named("other.example")))
        #expect(bench.queue.pause(nil, at: bench.clock.now).map(\.wasShown) == [true, true])
    }

    /// Another session's hold that came between the prompt being drawn and the click. It is stopped, and so are its
    /// retries, and the item it leaves says that the person was not asked about it.
    @Test func `a hold that Keep stopped covers before the prompt had listed it was not shown`() throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.session(1)))
        let listed = try bench.wait(bench.flow(Holder.session(2)))
        let prompt = try #require(bench.queue.prompt)
        #expect(prompt.alsoWaiting == [listed])
        let unseen = try bench.wait(bench.flow(Holder.session(3)))
        let ends = bench.answer(prompt.hold, .keepStopped, alsoDrawn: prompt.alsoWaiting).ends
        #expect(ends.map(\.hold) == [prompt.hold, listed, unseen])
        #expect(ends.map(\.ending) == [.keptStopped, .keptStopped, .keptStopped])
        #expect(ends.map(\.wasShown) == [true, true, false])

        let retry = try #require(bench.hold(bench.flow(Holder.session(3))).keptStop)
        #expect(retry.hold == unseen)
        var item = try ReviewItem(id: ReviewItemID(rawValue: Fixture.id(3)), #require(ends.last))
        item.count(retry)
        #expect(item.cause == .held(.keptStopped, wasShown: false))
        #expect(item.flows == 2)
    }

    /// A second hold of the same session and place, for the flows past the most one hold takes. An answer that lasts
    /// covers it too.
    @Test(arguments: [HoldChoice.allowForSession, .addToScope])
    func `nor was one that an answer that lasts let through before the prompt had listed it`(
        _ choice: HoldChoice
    ) throws {
        for isListed in [true, false] {
            var bench = HoldBench()
            for _ in 0 ..< WaitingHold.mostFlows {
                bench.hold(bench.flow())
            }
            let drawn = try #require(bench.queue.prompt)
            let other = try bench.wait(bench.flow())
            let answer = try choice == .addToScope ? .addToScope : HoldResolution.Answer.allowForSession(bench.grant())
            let ends = bench.answer(drawn.hold, answer, alsoDrawn: isListed ? [other] : []).ends
            #expect(ends.map(\.hold) == [drawn.hold, other])
            #expect(ends.map(\.wasShown) == [true, isListed])
        }
    }

    // MARK: What one answer to two holds may leave behind

    /// One Keep stopped can end a web view's hold and its app's at the same moment. The app's record says where it
    /// went, so that moment is not for storing beside the web view's.
    @Test(arguments: [false, true])
    func `nothing stored of a web view's hold shares the moment its app's was answered`(_ isAppFirst: Bool) throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.signedApp, isBrowser: !isAppFirst))
        bench.clock.advance(seconds: 1)
        bench.hold(bench.flow(Holder.signedApp, isBrowser: isAppFirst))
        bench.clock.advance(seconds: 1)
        let ends = try bench.choose(.keepStopped).ends
        let app = try #require(ends.first { $0.record.place != .notKept })
        let web = try #require(ends.first { $0.record.place == .notKept })
        #expect(app.endedToStore == bench.clock.now.wall)
        #expect(web.endedToStore == nil)
        #expect(web.wasShown == app.wasShown)
        let items = [app, web].map { ReviewItem(id: ReviewItemID(rawValue: Fixture.id(2)), $0) }
        #expect(items[0].lastSeen == bench.clock.now.wall)
        #expect(items[1].lastSeen == web.record.paused.wall)
        #expect(Set(items.flatMap { [$0.firstSeen, $0.lastSeen] }).count == 3)
    }
}
