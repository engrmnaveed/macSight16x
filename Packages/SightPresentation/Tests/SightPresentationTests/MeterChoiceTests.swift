// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The menu bar's meter with what a person chose for it (E2, BAR-4; docs/engineering/views.md §17.7): its rows and
/// their order are shown at once, and at five seconds the meter asks for nothing to be read faster.
@Suite(.hangCeiling)
@MainActor
struct MeterChoiceTests {
    typealias Fix = Meter

    private static let watched = VitalsAttention(watched: MeterSources.all)

    /// Lets a change of the settings reach the meter, and the board tell the provider.
    private func settle(_ board: AttentionBoard) async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        await board.settle()
    }

    // MARK: The rows

    @Test func `a choice of rows is shown at once, from the levels last read`() {
        let (presenter, display) = MeterPresenterTests.presenter()
        presenter.present(Fix.readings(at: Fix.start))
        presenter.setRows([.network, .cpu])
        #expect(display.shown.map(\.image.picture.rows) == [[1, 2, 4, 0], [4, 1]])
        #expect(presenter.picture?.rows == [4, 1])
        presenter.setRows([.network, .cpu])
        #expect(display.shown.count == 2)
        presenter.setRows(MeterRow.allCases)
        #expect(display.shown.last?.image.picture.rows == [1, 2, 4, 0])
    }

    @Test func `a choice made before the first readings shows nothing, and holds for them`() {
        let (presenter, display) = MeterPresenterTests.presenter()
        presenter.setRows([.memory])
        #expect(display.shown.isEmpty)
        #expect(presenter.picture == nil)
        presenter.present(Fix.readings(at: Fix.start))
        #expect(display.shown.map(\.image.picture.rows) == [[2]])
    }

    /// A row that is off is still worked out, so it comes back at its level and not after a few reads.
    @Test func `a row that was off comes back at the level it has now`() {
        let (presenter, display) = MeterPresenterTests.presenter()
        presenter.setRows([.memory])
        for second in 0 ..< 10 {
            presenter.present(Fix.readings(at: Fix.at(second), cpu: second < 5 ? 0.23 : 0.9))
        }
        #expect(display.shown.count == 1)
        presenter.setRows([.cpu, .memory])
        #expect(display.shown.last?.image.picture.rows == [4, 2])
    }

    @Test func `the meter follows the settings from the start, and through each change`() async {
        let calm = await MeterFeedTests.calmFeed()
        let settings = AppSettings(storage: nil, meterRows: MeterSources.rows)
        settings.meter.move(.network, to: 0)
        calm.feed.follow(settings)
        _ = await calm.feed.begin()
        #expect(calm.display.shown.map(\.image.picture.rows) == [[2, 1, 2, 0]])
        settings.meter.setShown(false, for: .memory)
        await settle(calm.board)
        #expect(calm.display.shown.last?.image.picture.rows == [2, 1, 0])
    }

    /// What VoiceOver says of the item is what the meter shows, at once and not from the next count.
    @Test func `the item's label counts agents only while their row is on`() async {
        let calm = await MeterFeedTests.calmFeed()
        let settings = AppSettings(storage: nil, meterRows: Set(MeterRow.allCases))
        let source = ScriptedAgents(MeterAgentsTests.running(2))
        calm.feed.countAgents { await source.count() }
        calm.feed.follow(settings)
        _ = await calm.feed.begin()
        await MeterAgentsTests.settle { calm.display.shown.last?.image.picture.rows == [1, 2, 2, 2] }
        #expect(calm.display.shown.last?.label == "16x Sight, 2 agents running")
        settings.meter.setShown(false, for: .agents)
        await settle(calm.board)
        #expect(calm.display.shown.last?.label == "16x Sight, vitals only")
        settings.meter.setShown(true, for: .agents)
        await settle(calm.board)
        #expect(calm.display.shown.last?.label == "16x Sight, 2 agents running")
        #expect(await source.asked == 1)
    }

    // MARK: Starting and stopping

    /// Stopped, the meter keeps its last picture and asks for nothing new, whatever is chosen. Started again, it
    /// begins with what stands then.
    @Test func `a choice made while the meter is stopped reaches it only when it starts again`() async {
        let calm = await MeterFeedTests.calmFeed()
        let settings = AppSettings(storage: nil, meterRows: MeterSources.rows)
        calm.feed.start(following: settings)
        await MeterAgentsTests.settle { !calm.display.shown.isEmpty }
        calm.feed.stop()
        settings.meter.setShown(false, for: .cpu)
        settings.meterPace = .everyFiveSeconds
        await settle(calm.board)
        #expect(calm.display.shown.map(\.image.picture.rows) == [[1, 2, 2, 0]])
        #expect(await calm.provider.attentions == [Self.watched])
        calm.feed.start(following: settings)
        await settle(calm.board)
        #expect(calm.display.shown.last?.image.picture.rows == [2, 2, 0])
        #expect(await calm.provider.attentions == [Self.watched, .background])
        calm.feed.stop()
    }

    // MARK: The pace

    @Test func `at five seconds the meter asks for nothing to be read faster`() async {
        let calm = await MeterFeedTests.calmFeed()
        let settings = AppSettings(storage: nil, meterRows: MeterSources.rows)
        settings.meterPace = .everyFiveSeconds
        calm.feed.follow(settings)
        _ = await calm.feed.begin()
        #expect(await calm.provider.attentions == [.background])
        // It is shown all the same, from what was read.
        #expect(calm.display.shown.count == 1)
    }

    @Test func `a change of pace is told at once, both ways`() async {
        let calm = await MeterFeedTests.calmFeed()
        let settings = AppSettings(storage: nil, meterRows: MeterSources.rows)
        calm.feed.follow(settings)
        _ = await calm.feed.begin()
        for pace in [MeterPace.everyFiveSeconds, .everySecond] {
            settings.meterPace = pace
            await settle(calm.board)
        }
        #expect(await calm.provider.attentions == [Self.watched, .background, Self.watched])
    }

    /// Read every five seconds, each read changes the picture once, and the row does not go dark between two.
    @Test func `read every five seconds, the meter changes with each read and never goes dark`() async {
        let calm = await MeterFeedTests.calmFeed()
        calm.feed.setPace(.everyFiveSeconds)
        _ = await calm.feed.begin()
        for second in 1 ... 20 {
            let time = Fix.at(second)
            var updates: [VitalsUpdate] = []
            if second.isMultiple(of: 5) {
                updates = await [
                    calm.provider.record(MeterSample.cpu(second > 5 ? 0.9 : 0.23, at: time)),
                    calm.provider.record(MeterSample.memory(0.61, pressure: .normal, at: time)),
                    calm.provider.record(MeterSample.network(received: 2000, sent: 7000, at: time)),
                ]
            }
            calm.clock.set(time.addingTimeInterval(0.01))
            for update in updates {
                await calm.feed.take(update)
            }
            // Worked out again at every second, as when something else asks, the picture stands.
            await calm.feed.present()
            #expect(calm.display.shown.last?.image.picture.rows[0] == (second < 10 ? 1 : 4), "\(second)")
        }
        #expect(calm.display.shown.count == 2)
    }

    /// How many agents run is asked with each picture, so every five seconds, and an answer stands for ten (§6.3).
    @Test func `at five seconds the agents' row stays lit from one answer to the next`() async {
        let calm = await MeterFeedTests.calmFeed()
        calm.feed.setPace(.everyFiveSeconds)
        let source = ScriptedAgents(MeterAgentsTests.running(2))
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await MeterAgentsTests.settle { MeterAgentsTests.rows(calm).last == 2 }
        for time in 1 ... 6 {
            calm.clock.set(Fix.at(time * 5).addingTimeInterval(0.01))
            await calm.feed.present()
            await MeterAgentsTests.settle { await source.asked == time + 1 }
            await settle(calm.board)
        }
        #expect(MeterAgentsTests.rows(calm).drop { $0 == 0 }.allSatisfy { $0 == 2 })
        #expect(await source.asked == 7)
    }

    /// The meter asks for nothing at five seconds, so Glance asks for all that its strip shows, and a dropdown keeps
    /// that.
    @Test func `with the meter at five seconds, what Glance shows is still read every second`() async {
        let wired = await GlanceAttentionTests.wired()
        wired.meter.setPace(.everyFiveSeconds)
        await wired.board.settle()
        await wired.glance.open()
        await wired.board.settle()
        await wired.glance.show(.cpu)
        await wired.board.settle()
        await wired.glance.back()
        await wired.board.settle()
        wired.glance.close()
        await wired.board.settle()
        #expect(await wired.provider.attentions == [
            Self.watched,
            .background,
            VitalsAttention(watched: GlanceAttentionTests.withBattery),
            .background,
        ])
    }

    // MARK: What a build can light

    /// The rows Settings lists are the ones the meter can light: with everything as busy as it can be, those and no
    /// others are lit.
    @Test func `the rows offered are those the meter can light`() {
        var quantizer = MeterQuantizer()
        let levels = quantizer.levels(for: Fix.readings(at: Fix.start, cpu: 1, memory: 1, pressure: .high))
        #expect(Set(MeterRow.allCases.filter { levels[$0] > 0 }) == MeterSources.rows)
    }
}
