// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// "Working" is said only when something of a session was seen in the last five minutes (the lead's ruling on the
/// check of the Agents list's feed): what was seen to happen, and what was only found.
struct OngoingSessionSeenTests {
    static let notKnown = Figure<Duration>(notKnown: .notReported)

    /// The sampling source counts no byte, so with it no session is ever called idle, one with no connection included.
    /// One of which something was seen in the last five minutes is working, whatever else went unseen.
    @Test func `with a source that counts nothing no session is idle, and one seen active lately is working`() throws {
        let agent = try Subjects.registered("Codex")
        let opened = try SampleDay.record(
            agent, Places.service("svc-a"), bytes: .unknown(.notCovered), from: Clock.at(200), seen: Clock.at(5000),
            sampled: true
        )
        for (today, seen) in [(ActorsToday([]), 10.0), (ActorsToday([opened]), 200)] {
            for (moment, activity) in [
                (seen + 1, AgentRun.Activity.working), (seen + 300, .working), (seen + 301, .notCovered),
                (5000, .notCovered),
            ] {
                let run = try OngoingSessionTests.session(agent).run(
                    today: today, at: Marks.watermark(at: moment), countedSince: .unknown(.notCovered)
                )
                #expect(run.activity == activity, "at \(moment)")
            }
        }
    }

    /// The first look after a gap finds what is open then. That it opened was not seen, nor when.
    @Test func `what the first look after a gap finds is not something seen to happen`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let gap = try Marks.gap(300, 1000)
        for (opened, activity) in [(1000.0, AgentRun.Activity.notCovered), (1001, .working)] {
            let record = try SampleDay.record(
                agent, place, bytes: .unknown(.notCovered), from: Clock.at(opened), sampled: true
            )
            let run = try OngoingSessionTests.session(agent).run(
                today: ActorsToday([gap, record]), at: Marks.watermark(at: 1100), countedSince: .unknown(.notCovered)
            )
            #expect(run.activity == activity, "opened at \(opened)")
        }
    }

    /// A gap hides what happened inside it, and nothing of what was seen before it or after it.
    @Test func `what was seen on either side of a gap still counts`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let gap = try Marks.gap(300, 400)
        let id = ConnectionID()
        func record(_ sent: UInt64, seen: Double, end: Double? = nil) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: agent, destination: place, bytes: .known(ByteCounts(sent: sent, received: 0)),
                firstSeen: 290, lastSeen: seen, end: end
            ))
        }
        func activity(_ inputs: [BurstGrouper.Input], at moment: Double) throws -> AgentRun.Activity {
            try OngoingSessionTests.session(agent)
                .run(today: ActorsToday(inputs), at: Marks.watermark(at: moment)).activity
        }
        let before = try [record(100, seen: 290), gap]
        #expect(try activity(before, at: 590) == .working)
        #expect(try activity(before, at: 600) == .notCovered, "nothing seen since the gap")
        #expect(try activity(before, at: 701) == .idle(since: Clock.at(400), activeToday: Self.notKnown))
        // It carried more, or ended, somewhere in the gap: the look that ends the gap says so, and not when.
        for inside in try [record(200, seen: 400), record(200, seen: 400, end: 400)] {
            #expect(try activity(before + [inside], at: 600) == .notCovered)
        }
        #expect(try activity(before + [record(200, seen: 500)], at: 600) == .working)
    }

    /// A source told of every start finds some connections already open when it begins. What such a one had carried by
    /// then says nothing of when; what it carries more from then on is seen.
    @Test func `a connection found already open is not one seen to open`() throws {
        let agent = try Subjects.registered("Codex")
        let place = try Places.service("svc-a")
        let id = ConnectionID()
        func record(_ sent: UInt64, seen: Double) throws -> BurstGrouper.Input {
            try .connection(Flow.record(
                id, subject: agent, destination: place, bytes: .known(ByteCounts(sent: sent, received: 0)),
                firstSeen: 1000, firstSeenIsStart: false, lastSeen: seen
            ))
        }
        func activity(_ inputs: [BurstGrouper.Input]) throws -> AgentRun.Activity {
            try OngoingSessionTests.session(agent).run(
                today: ActorsToday(inputs), at: Marks.watermark(at: 1100), countedSince: .known(Clock.at(1000))
            ).activity
        }
        let found = try record(700, seen: 1000)
        #expect(try activity([found]) == .notCovered)
        #expect(try activity([found, record(700, seen: 1050)]) == .notCovered)
        #expect(try activity([found, record(800, seen: 1050)]) == .working)
    }

    /// A session seen to begin was seen to do that. One that Sight found running was not.
    @Test func `beginning is something seen, and being found is not`() throws {
        let agent = try Subjects.registered("Codex")
        for (start, activity) in [
            (AgentRun.Start.began(Clock.at(0)), AgentRun.Activity.working), (.seenSince(Clock.at(0)), .notCovered),
        ] {
            let session = OngoingSession(
                subject: agent, project: .none, start: start, activity: SessionActivity(covering: [.process])
            )
            #expect(try session.run(today: ActorsToday([]), at: Marks.watermark(at: 100)).activity == activity)
            let idle = try session.run(today: ActorsToday([]), at: Marks.watermark(at: 301)).activity
            #expect(idle == .idle(since: Clock.at(0), activeToday: Self.notKnown))
        }
    }
}
