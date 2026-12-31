// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

@Suite(.hangCeiling)
@MainActor
struct ForgetDayTests {
    @Test(arguments: [true, false])
    func `hidden timelines have no old words or places after a late answer`(stopping: Bool) async throws {
        let first = try NetworkFeedAgainTests.source(holding: [2])
        let second = try NetworkFeedAgainTests.source(holding: [2])
        let activity = ActivityFeedAgainTests.feed(of: first)
        let network = NetworkDay.feed(second.inputs)
        activity.setShown(true)
        network.setShown(true)
        await activity.settle()
        await network.settle()
        #expect(try !ActivityFeedAgainTests.spoken(activity).isEmpty)
        #expect(try !NetworkFeedAgainTests.services(network).isEmpty)
        let wording = try #require(activity.wording)
        let keeper = try #require(network.keeper)
        activity.refresh()
        network.refresh()
        await first.gate.waitForArrivals(1)
        await second.gate.waitForArrivals(1)
        activity.setShown(false)
        network.setShown(false)
        if stopping {
            activity.stopDay()
            network.stopDay()
        } else {
            activity.dayBeganAgain()
            network.dayBeganAgain()
        }
        await first.gate.letOneThrough()
        await second.gate.letOneThrough()
        await activity.settle()
        await network.settle()
        await activity.beginning?.value
        await network.beginning?.value
        #expect(activity.page == nil && network.page == nil)
        #expect(await wording.keepsNothing)
        #expect(await keeper.standing == nil)
    }

    @Test(arguments: [true, false])
    func `old rows do not return on any hidden page`(stopping: Bool) async throws {
        let agents = try AgentsDay.agents()
        let gate = Gate()
        let feed = AgentsDay.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        let glance = GlanceActorsFeedTests.feed { moment in
            await gate.pass()
            return agents.reading(at: moment)
        }
        let day = try NowStage.sample(gate: gate)
        let stage = NowStage(look: NowLastLook.controlled(), source: { day })
        await stage.connect(.connected)
        feed.setShown(true)
        glance.show(.connected)
        stage.feed.setShown(true)
        await gate.waitForArrivals(3)
        feed.setShown(false)
        glance.hide()
        stage.feed.setShown(false)
        if stopping {
            feed.stopDay()
            glance.stopDay()
            stage.feed.stopDay()
        } else {
            feed.dayBeganAgain()
            glance.dayBeganAgain()
            stage.feed.dayBeganAgain()
        }
        for _ in 0 ..< 3 {
            await gate.letOneThrough()
        }
        await feed.settle()
        await glance.settle()
        await stage.settle()
        #expect(feed.page == nil)
        #expect(glance.actors == .loading(.activeNow))
        #expect(glance.status.sentence == "Vitals are live.")
        #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
        #expect(stage.look.moment == nil)
    }

    @Test func `a last look can be forgotten without a window`() {
        let look = NowLastLook.controlled()
        look.showed(connectionsReadThrough: .known(AgentsDay.now), at: AgentsDay.now)
        look.ended()
        let previous = look.budget
        #expect(look.moment != nil)
        look.forget()
        #expect(look.moment == nil && previous !== look.budget)
    }
}
