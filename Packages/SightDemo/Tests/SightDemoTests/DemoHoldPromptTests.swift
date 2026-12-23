// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import SightPolicy
import Testing

/// What the hold prompt of demo mode is made from (`DemoHold`, `--demo-hold`), against the sample day that every other
/// screen shows at the same moment.
struct DemoHoldPromptTests {
    static func make() throws -> DemoHold {
        try DemoHold(
            scenario: Day.scenario, activity: Activity.make(), registry: #require(Bundled.registry)
        )
    }

    @Test func `it is asked about six seconds into the hold, with 24 seconds left`() throws {
        #expect(DemoHold.asked(in: Day.scenario) == DemoHoldTests.asked)
        let hold = try Self.make()
        let prompt = try #require(hold.queue.prompt)
        #expect(try prompt == DemoHoldTests.prompt())
        #expect(hold.moment(after: .zero) == DemoReview.moment(DemoHoldTests.asked))
        #expect(prompt.deadline - hold.moment(after: .zero).steady == 24 * PolicyTime.microsecondsPerSecond)
    }

    @Test func `its time goes on from there, on both clocks`() throws {
        let hold = try Self.make()
        let start = hold.moment(after: .zero)
        for (passed, microseconds) in [
            (Duration.microseconds(1), 1), (.milliseconds(1500), 1_500_000), (.seconds(24), 24_000_000),
        ] as [(Duration, Int64)] {
            let later = hold.moment(after: passed)
            #expect(later.steady == start.steady + microseconds)
            #expect(later.wall == start.wall.adding(microseconds: microseconds))
        }
    }

    @Test func `its words are the copy guide's prompt`() throws {
        let hold = try Self.make()
        let prompt = try #require(hold.queue.prompt)
        #expect(try hold.words(of: prompt, context: Activity.context) == DemoHoldWordsTests.text())
    }

    @Test func `its policy is the sample day's, and compiles with what an answer changes`() throws {
        let hold = try Self.make()
        #expect(try hold.policy == SampleDayPolicy.make().admitted)
        let prompt = try #require(hold.queue.prompt)
        for choice in [HoldChoice.allowForSession, .addToScope] {
            let change = try #require(prompt.change(
                for: choice, at: hold.moment(after: .seconds(1)).wall, with: hold.compiler,
                startingFrom: .codingAgent, newID: { UUID() }
            ))
            let changed = try hold.compiler.admit(hold.policy.policy.applying(change), changedFrom: hold.policy)
            #expect(try hold.compile(changed, generation: 7).header.generation == 7)
        }
    }

    // MARK: The day around it

    /// Every other screen reads the session's clock, so none is past the hold that the prompt asks about.
    @Test func `a session started at the hold stands at that moment, with the hold waiting`() throws {
        let session = DemoSession(scenario: Day.scenario)
        session.startAtHold()
        #expect(session.clock.now == DemoHoldTests.asked)
        let records = try Activity.records(Activity.make().inputs(through: session.clock.now))
        let held = try #require(records.last { $0.hold != nil })
        #expect(held.hold?.outcome == .waiting)
        #expect(try held.id == Self.make().queue.prompt?.first.flow)
    }

    @Test(arguments: [
        (["16x Sight", "--demo", "--demo-hold"], true),
        (["16x Sight", "--demo-hold", "--demo", "--demo-no-battery"], true),
        (["16x Sight", "--demo"], false),
        (["16x Sight", "--demo-hold"], false),
        (["--demo-hold", "--demo"], false),
        ([], false),
    ])
    func `the hold prompt is asked for beside the demo argument, and never without it`(
        arguments: [String],
        expected: Bool
    ) {
        #expect(DemoMode.showsHold(in: arguments) == expected)
    }

    @Test func `its launch argument has one name`() {
        #expect(DemoMode.holdArgument == "--demo-hold")
    }
}
