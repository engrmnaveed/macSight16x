// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// The inputs at any moment of the sample day are what a store that had read the connection stream from midnight
/// through that moment would give: the stream's changes so far, in its order, then the watermark.
struct DemoActivityOrderTests {
    /// Each change's moment and half a second either side, with the start and the end of the day.
    static var moments: [Date] {
        let scenario = Day.scenario
        let changes = Set(scenario.connectionChanges.map(\.time)).flatMap { time in
            [time.addingTimeInterval(-0.5), time, time.addingTimeInterval(0.5)]
        }
        return (changes + [scenario.dayStart, scenario.now]).sorted()
    }

    @Test func `inputs keep the stream's order around each change`() throws {
        let activity = try Activity.make()
        let changes = Day.scenario.connectionChanges
        let moments = Self.moments
        #expect(moments.count > 1000)
        for moment in moments {
            let inputs = activity.inputs(through: moment)
            let records = Activity.records(inputs)
            let expected = changes.filter { $0.time <= moment }
            #expect(records.map(\.id) == expected.compactMap(\.event.record?.id), "at \(moment)")
            #expect(records.map(\.lastSeen) == expected.map { $0.event.record?.lastSeen }, "at \(moment)")
            // The time only: a connection the timeline reads as sampled has an end that is not exact.
            #expect(records.map(\.end?.time) == expected.map { $0.event.record?.end?.time }, "at \(moment)")

            let times = records.map(Activity.moment)
            #expect(times == times.sorted(), "at \(moment)")
            #expect(times.allSatisfy { $0 <= moment }, "at \(moment)")

            guard case let .watermark(last) = inputs.last else {
                Issue.record("the inputs at \(moment) do not end with the watermark")
                continue
            }
            #expect(last == DemoActivity.watermark(at: moment))
            #expect(Activity.watermarks(inputs).count == 1)
            #expect(inputs.count == records.count + 1)
        }
    }

    @Test func `before the day nothing is read, and after now nothing more`() throws {
        let activity = try Activity.make()
        #expect(Activity.records(activity.inputs(through: Day.scenario.dayStart.addingTimeInterval(-1))).isEmpty)
        let atNow = Activity.records(activity.inputs(through: Day.now))
        let later = Activity.records(activity.inputs(through: Day.now.addingTimeInterval(3600)))
        #expect(later == atNow)
    }

    /// Two sessions that start at one instant come out in one order, by their actor's identifier, whatever order they
    /// were found in: the starts are gathered from a table whose order can change from run to run.
    @Test func `session starts at one instant keep one order`() throws {
        let start = Day.scenario.dayStart.addingTimeInterval(8 * 3600)
        let first = try Self.sessionStart(actor: "00000000-0000-0000-0000-000000000001", at: start)
        let second = try Self.sessionStart(actor: "00000000-0000-0000-0000-000000000002", at: start)
        let before = start.addingTimeInterval(-1)
        let earlier = try Self.sessionStart(actor: "00000000-0000-0000-0000-000000000003", at: before)
        #expect(DemoAttribution.inOrder([first, second, earlier]) == [earlier, first, second])
        #expect(DemoAttribution.inOrder([second, first, earlier]) == [earlier, first, second])
        #expect(DemoAttribution.inOrder([second, earlier, first]) == [earlier, first, second])
    }

    /// An agent's session start, for an actor with the identifier `actor`.
    private static func sessionStart(actor: String, at time: Date) throws -> SessionStart {
        let id = try #require(UUID(uuidString: actor))
        let subject = try Subject(
            id: ActorID(rawValue: id),
            session: SessionID(),
            kind: .agent,
            name: .observed(ObservedString("Sample agent")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: .known(true))
        )
        return try SessionStart(subject: subject, project: .unknown(.notReported), start: time)
    }
}
