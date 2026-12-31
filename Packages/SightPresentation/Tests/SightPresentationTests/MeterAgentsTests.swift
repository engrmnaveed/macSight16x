// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// A source of how many agents run that says what a test tells it to, counts the times it is asked, and can be held at
/// a gate, as a slow one is.
actor ScriptedAgents {
    private var answer: Observed<RunningAgents>
    private let gate: Gate?
    private(set) var asked = 0

    init(_ answer: Observed<RunningAgents>, heldAt gate: Gate? = nil) {
        self.answer = answer
        self.gate = gate
    }

    func say(_ answer: Observed<RunningAgents>) {
        self.answer = answer
    }

    func count() async -> Observed<RunningAgents> {
        asked += 1
        await gate?.pass()
        return answer
    }
}

/// The meter's last row and what the item's label says of it (docs/engineering/views.md §6.3): a cell for each agent
/// or bot that runs, up to four, unlit while how many is not known, and never a reason for the vitals to wait.
@Suite(.hangCeiling)
@MainActor
struct MeterAgentsTests {
    typealias Fix = Meter

    static func running(_ agents: Int, bots: Int = 0) -> Observed<RunningAgents> {
        .known(RunningAgents(agents: agents, bots: bots))
    }

    static func readings(at time: Date = Fix.start, agents: Observed<RunningAgents>?) -> MeterReadings {
        var readings = Fix.readings(at: time)
        readings.agents = agents
        return readings
    }

    static func presenter(
        isDemo: Bool = false,
        readsConnections: Bool = false
    ) -> (MeterPresenter<CountingDisplay>, CountingDisplay) {
        let display = CountingDisplay()
        let presenter = MeterPresenter(
            display: display,
            isDemo: isDemo,
            readsConnections: readsConnections,
            increasedContrast: false,
            formatter: GlanceTileText.formatter
        )
        return (presenter, display)
    }

    // MARK: - The row

    @Test(arguments: [(0, 0, 0), (1, 0, 1), (0, 1, 1), (2, 1, 3), (3, 1, 4), (4, 0, 4), (3, 9, 4), (.max, .max, 4)])
    func `the row lights a cell for each that runs, up to four`(agents: Int, bots: Int, cells: Int) {
        var quantizer = MeterQuantizer()
        #expect(quantizer.picture(for: Self.readings(agents: Self.running(agents, bots: bots))).rows[3] == cells)
    }

    @Test func `the row is unlit where nothing counts agents, and while how many run is not known`() {
        var quantizer = MeterQuantizer()
        #expect(quantizer.picture(for: Self.readings(agents: nil)).rows[3] == 0)
        #expect(quantizer.picture(for: Self.readings(agents: .unknown(.notReported))).rows[3] == 0)
    }

    @Test func `one that begins or ends shows at the next picture`() {
        var quantizer = MeterQuantizer()
        let cells = [1, 2, 1, 0, 3].enumerated().map { second, count in
            quantizer.picture(for: Self.readings(at: Fix.at(second), agents: Self.running(count))).rows[3]
        }
        #expect(cells == [1, 2, 1, 0, 3])
    }

    // MARK: - The label

    @Test func `the label says how many run, and changes with a picture that does not`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Self.readings(agents: Self.running(5)))
        presenter.present(Self.readings(at: Fix.at(1), agents: Self.running(5)))
        #expect(display.shown.map(\.label) == ["16x Sight, 5 agents running"])
        presenter.present(Self.readings(at: Fix.at(2), agents: Self.running(6)))
        #expect(display.shown.map(\.label) == ["16x Sight, 5 agents running", "16x Sight, 6 agents running"])
        #expect(display.shown.map(\.image.picture.rows[3]) == [4, 4])
        // The image is the one made before.
        #expect(display.made.count == 1)
    }

    @Test func `the label goes from none counted to cannot tell, to a number, and back`() {
        let (presenter, display) = Self.presenter()
        let readings: [Observed<RunningAgents>?] = [nil, .unknown(.notReported), Self.running(0), nil]
        for (second, agents) in readings.enumerated() {
            presenter.present(Self.readings(at: Fix.at(second), agents: agents))
        }
        #expect(display.shown.map(\.label) == [
            "16x Sight, vitals only",
            "16x Sight, can't tell which agents are running",
            "16x Sight, no agents found",
            "16x Sight, vitals only",
        ])
    }

    /// "Vitals only" would be untrue of a build that reads connections, whether its agents are counted or not.
    @Test func `where connections are read, none counted leaves the product's name alone`() {
        let (presenter, display) = Self.presenter(readsConnections: true)
        for (second, agents) in [nil, Self.running(2), nil].enumerated() {
            presenter.present(Self.readings(at: Fix.at(second), agents: agents))
        }
        #expect(display.shown.map(\.label) == ["16x Sight", "16x Sight, 2 agents running", "16x Sight"])
    }

    @Test func `where connections are read, the agents' row turned off leaves the product's name alone too`() {
        let (presenter, display) = Self.presenter(readsConnections: true)
        presenter.present(Self.readings(agents: Self.running(2)))
        presenter.setRows([.cpu, .memory, .network])
        #expect(display.shown.map(\.label) == ["16x Sight, 2 agents running", "16x Sight"])
    }

    @Test func `in demo mode the label says so beside the count`() {
        let (presenter, display) = Self.presenter(isDemo: true)
        presenter.present(Self.readings(agents: Self.running(2, bots: 1)))
        #expect(display.shown.map(\.label) == ["16x Sight, demo mode, 2 agents and 1 bot running"])
    }

    /// The label says what the meter shows. The count goes on being taken, so the row comes back with the one of now.
    @Test func `with the agents' row off the label counts none, and with it on again it counts them`() {
        let (presenter, display) = Self.presenter()
        presenter.present(Self.readings(agents: Self.running(2)))
        presenter.setRows([.cpu, .memory, .network])
        for (second, agents) in [Self.running(3), .unknown(.notReported), Self.running(1, bots: 1)].enumerated() {
            presenter.present(Self.readings(at: Fix.at(second + 1), agents: agents))
        }
        #expect(display.shown.map(\.label) == ["16x Sight, 2 agents running", "16x Sight, vitals only"])
        presenter.setRows([.agents, .cpu, .memory, .network])
        #expect(display.shown.last?.label == "16x Sight, 1 agent and 1 bot running")
        #expect(display.shown.last?.image.picture.rows.first == 2)
    }

    @Test func `with the agents' row off from the start the label never counts one`() {
        let (presenter, display) = Self.presenter(isDemo: true)
        presenter.setRows([.memory])
        presenter.present(Self.readings(agents: Self.running(2)))
        #expect(display.shown.map(\.label) == ["16x Sight, demo mode"])
    }

    // MARK: - The feed

    /// Wait for the picture itself. The suite's hang limit cancels the wait and fails the test.
    static func settle(
        at location: SourceLocation = #_sourceLocation,
        until isDone: @MainActor () async -> Bool
    ) async {
        while await !isDone() {
            guard !Task.isCancelled else {
                Issue.record("The meter did not settle", sourceLocation: location)
                return
            }
            await Task.yield()
        }
    }

    static func rows(_ calm: MeterFeedTests.CalmFeed) -> [Int] {
        calm.display.shown.map(\.image.picture.rows[3])
    }

    @Test func `an answer is shown when it comes, not a wakeup later`() async {
        let calm = await MeterFeedTests.calmFeed()
        let source = ScriptedAgents(Self.running(2))
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await Self.settle { Self.rows(calm).last == 2 }
        #expect(Self.rows(calm) == [0, 2])
        #expect(await source.asked == 1)
    }

    @Test func `a source set before the meter begins makes no picture`() async {
        let calm = await MeterFeedTests.calmFeed()
        let source = ScriptedAgents(Self.running(2))
        calm.feed.countAgents { await source.count() }
        #expect(calm.feed.countingAgents == nil)
        #expect(calm.feed.picturesWorkedOut == 0)
        #expect(await source.asked == 0)
    }

    @Test func `a source set while the meter runs is asked at once, and again at each wakeup`() async {
        let calm = await MeterFeedTests.calmFeed()
        _ = await calm.feed.begin()
        let source = ScriptedAgents(Self.running(1))
        calm.feed.countAgents { await source.count() }
        await Self.settle { Self.rows(calm).last == 1 }
        await source.say(Self.running(3))
        await calm.feed.present()
        await Self.settle { Self.rows(calm).last == 3 }
        #expect(Self.rows(calm).suffix(2) == [1, 3])
        #expect(await source.asked == 2)
    }

    /// As when the sampler is turned off or gets stuck, and then looks again: the number it gave last stands for
    /// nothing once it says that it does not know.
    @Test func `a source that no longer knows puts the row out, and lights it when it knows again`() async {
        let calm = await MeterFeedTests.calmFeed()
        let source = ScriptedAgents(Self.running(3, bots: 1))
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await Self.settle { Self.rows(calm).last == 4 }
        await source.say(.unknown(.notCovered))
        await calm.feed.present()
        await Self.settle { Self.rows(calm).last == 0 }
        await source.say(Self.running(1))
        await calm.feed.present()
        await Self.settle { Self.rows(calm).last == 1 }
        #expect(Self.rows(calm) == [0, 4, 0, 1])
        #expect(calm.display.shown.map(\.label).suffix(3) == [
            "16x Sight, 3 agents and 1 bot running",
            "16x Sight, can't tell which agents are running",
            "16x Sight, 1 agent running",
        ])
    }

    @Test func `the same answer again makes no picture of its own`() async {
        let calm = await MeterFeedTests.calmFeed()
        let source = ScriptedAgents(Self.running(2))
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await Self.settle { Self.rows(calm).last == 2 }
        let before = calm.feed.picturesWorkedOut
        for _ in 0 ..< 5 {
            await calm.feed.present()
            await calm.feed.countingAgents?.value
        }
        #expect(calm.feed.picturesWorkedOut == before + 5)
        #expect(await source.asked == 6)
    }

    @Test func `a source taken away leaves the row unlit, and what it says later is not taken`() async {
        let calm = await MeterFeedTests.calmFeed()
        let gate = Gate()
        let source = ScriptedAgents(Self.running(2), heldAt: gate)
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await Self.settle { Self.rows(calm).last == 2 }
        await calm.feed.present()
        await gate.waitForArrivals(2)
        let pending = calm.feed.countingAgents
        calm.feed.countAgents(by: nil)
        await Self.settle { Self.rows(calm).last == 0 }
        #expect(calm.display.shown.last?.label == "16x Sight, vitals only")
        await source.say(Self.running(4))
        await gate.letOneThrough()
        await pending?.value
        await calm.feed.present()
        #expect(Self.rows(calm).last == 0)
        #expect(calm.display.shown.last?.label == "16x Sight, vitals only")
    }

    /// The source made when the record is deleted is not kept waiting by the one before it, whose answer is dropped.
    @Test func `a new source is asked while the one before has not answered`() async {
        let calm = await MeterFeedTests.calmFeed()
        let gate = Gate()
        let old = ScriptedAgents(Self.running(4), heldAt: gate)
        calm.feed.countAgents { await old.count() }
        _ = await calm.feed.begin()
        await gate.waitForArrivals(1)
        let pending = calm.feed.countingAgents
        let new = ScriptedAgents(Self.running(1))
        calm.feed.countAgents { await new.count() }
        await Self.settle { Self.rows(calm).last == 1 }
        #expect(Self.rows(calm).last == 1)
        await gate.letOneThrough()
        await pending?.value
        await calm.feed.present()
        #expect(Self.rows(calm).max() == 1)
    }

    /// Slow as the source is, it is not asked on a clock of its own: only with a picture.
    @Test func `the source is not asked between pictures`() async {
        let calm = await MeterFeedTests.calmFeed()
        let source = ScriptedAgents(Self.running(2))
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await Self.settle { Self.rows(calm).last == 2 }
        #expect(calm.feed.countingAgents == nil)
        #expect(await source.asked == 1)
    }
}
