// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

extension RecordingNotice {
    static let examples: [Self] = [
        .opening, .anotherCopy, .copyUnknown, .notOpened, .newer, .damage, .lists, .held, .heldLong, .writeFailed,
        .paused, .deleting, .clearing, .clearingFailed, .noRoom(needed: nil), .noRoom(needed: "1.2 GB"),
    ]
}

@Suite(.hangCeiling)
@MainActor
struct RecordingNoticeTests {
    @Test(arguments: RecordingNotice.examples)
    func `only the earlier lists that may be shown stay`(_ notice: RecordingNotice) async throws {
        let records = try NetworkDay.crowd(3)
        let source = DaySource.telling(coverage: .names(.exact)) { position, _ in
            DayToldPagesTests.telling(after: position, mark: 1, position == nil ? records : [])
        }
        let activity = ActivityFeed.of(source, context: ActivityDemoTests.context, now: { NetworkDay.now })
        let network = NetworkDay.feed(of: source)
        activity.setShown(true)
        network.setShown(true)
        await activity.settle()
        await network.settle()
        let before = try ActivityFeedAgainTests.spoken(activity)
        let places = try NetworkFeedAgainTests.services(network)
        #expect(!before.isEmpty && places.count == 3)
        activity.recordingChanged(notice)
        network.recordingChanged(notice)
        await activity.settle()
        await network.settle()
        switch notice {
        case .held, .heldLong, .writeFailed:
            let timeline = try ActivityFeedAgainTests.timeline(activity)
            #expect(timeline.notes.first == notice.line && timeline.mayHaveMissed)
            #expect(try ActivityFeedAgainTests.spoken(activity) == before)
            guard case let .list(list) = network.page else {
                Issue.record("lost earlier destinations")
                return
            }
            #expect(list.notes.first == notice.line)
            #expect(list.headline?.contains("Sight saw") == true)
            #expect(list.closing == nil)
            #expect(try NetworkFeedAgainTests.services(network) == places)
        default:
            #expect(activity.page == .unavailable(notice.line))
            #expect(network.page == .unavailable(NetworkUnavailable(title: notice.title, detail: notice.detail)))
        }
        activity.recordingChanged(nil)
        network.recordingChanged(nil)
        await activity.settle()
        await network.settle()
        #expect(try ActivityFeedAgainTests.spoken(activity) == before)
        #expect(try NetworkFeedAgainTests.services(network) == places)
        #expect(try !ActivityFeedAgainTests.timeline(activity).notes.contains(notice.line))
    }

    @Test(arguments: RecordingNotice.examples)
    func `what each page knows about running agents while recording is interrupted`(
        _ notice: RecordingNotice
    ) async throws {
        let sample = try GivenDay.sample().knowing(notStored: 2)
        let empty = WhoRunsNotKnownTests.nobody()
        for (day, extra) in [
            (sample, " 2 agents are running that aren't listed."),
            (empty, ""),
            (empty.knowing(notStored: 1), " An agent is running that isn't listed."),
            (empty.knowingNobody(hasStopped: true), " Sight can't tell right now which agents are running."),
        ] {
            try await check(day, extra: extra, notice: notice)
        }
    }

    private func check(_ day: GivenDay, extra: String, notice: RecordingNotice) async throws {
        let reading = day.reading
        let agents = AgentsDay.feed { _ in reading }
        let glance = GlanceActorsFeedTests.feed { _ in reading }
        let stage = NowStage(source: { NowStage.given(day) })
        agents.recordingChanged(notice)
        glance.recordingChanged(notice)
        stage.feed.recordingChanged(notice)
        agents.setShown(true)
        glance.show(.connected)
        await stage.connect(.connected)
        await stage.show()
        await agents.settle()
        await glance.settle()
        defer { stage.feed.stopDay() }
        if notice.keepsRuns {
            let words = notice.line + extra
            let count = reading.sessions.count
            if count == 0 {
                #expect(agents.page == .unavailable(AgentsUnavailable(title: words)))
            } else {
                let list = try AgentsDay.list(agents.page)
                #expect(list.notice == words && list.status.isEmpty)
                #expect(list.agents.count + list.bots.count == count && list.footnote == nil)
            }
            let strip = try GlanceDay.list(glance.actors)
            #expect(strip.notice == words && strip.more == nil)
            #expect(strip.rows.count == count && strip.online == nil)
            let now = try stage.day()
            #expect(now.notice == words && now.actors.rows.count == count)
            #expect(now.lines == nil && now.actors.more == nil)
        } else {
            #expect(agents.page == .unavailable(AgentsUnavailable(title: notice.title, detail: notice.detail)))
            #expect(glance.actors == .unavailable(notice.line))
            #expect(stage.feed.page.content == .unavailable(notice.line))
        }
        #expect(glance.status.sentence == "Vitals are live.")
        #expect(stage.feed.page.status?.detail?.contains("working") != true)
        agents.recordingChanged(nil)
        glance.recordingChanged(nil)
        stage.feed.recordingChanged(nil)
        await agents.settle()
        await glance.settle()
        await stage.settle()
        if !reading.sessions.isEmpty {
            #expect(try AgentsDay.list(agents.page).notice == "2 more are running that aren't listed yet.")
        }
    }

    @Test(arguments: [GapReason.fellBehind, .subscriberFellBehind])
    func `a lost interval makes the same plain statement on both pages`(_ reason: GapReason) async throws {
        let start = NetworkDay.at(3, 25)
        for length in [35.0, 60.0] {
            let gap = try #require(StreamGap(
                stream: .connections, from: start, to: start.addingTimeInterval(length), reason: .known(reason)
            ))
            let source = ActivityFeedTests.source([gap])
            let (activity, network) = try await DayToldPagesTests.pages(of: source)
            guard case let .timeline(timeline) = activity, case let .empty(empty) = network else {
                Issue.record("neither page may drop the gap")
                return
            }
            let long = "Sight may have missed connections from 03:25 to 03:26."
            let short = "Sight may have missed connections for 35 seconds at 03:25."
            #expect(timeline.gaps.first?.text == (length < 60 ? short : long))
            let around = "Sight may have missed connections around 03:25."
            #expect(empty.notes.contains(length < 60 ? around : long))
        }
    }
}
