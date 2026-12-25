// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The meter fed from a provider: the first picture when it begins, then one picture per sampler wakeup, the
/// sampler's attention while the meter can be seen, and the item left alone while it cannot.
@Suite(.hangCeiling)
@MainActor
struct MeterFeedTests {
    typealias Fix = Meter

    /// A feed over a scripted provider, with its counting display and its clock.
    struct CalmFeed {
        let feed: MeterFeed<CountingDisplay>
        let display: CountingDisplay
        let provider: ScriptedProvider
        let clock: TestNow
        let board: AttentionBoard

        /// Tells the feed and the board whether the meter can be seen, as the app does, and waits until the provider
        /// has been told.
        @MainActor
        func setVisibility(_ visibility: MeterVisibility) async {
            feed.setVisibility(visibility)
            board.setVisibility(visibility)
            await board.settle()
        }
    }

    /// A feed over a scripted provider with the calm sample read at `Fix.start`.
    static func calmFeed() async -> CalmFeed {
        let provider = ScriptedProvider()
        await provider.record(MeterSample.cpu(0.23, at: Fix.start))
        await provider.record(MeterSample.memory(0.61, pressure: .normal, at: Fix.start))
        await provider.record(MeterSample.network(received: 2000, sent: 7000, at: Fix.start))
        let clock = TestNow(Fix.start.addingTimeInterval(0.01))
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: provider, processes: nil, now: clock.closure)
        let feed = MeterFeed(provider: provider, now: clock.closure, presenter: presenter, board: board)
        return CalmFeed(feed: feed, display: display, provider: provider, clock: clock, board: board)
    }

    @Test func `the first picture is worked out when the feed begins`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let display = calm.display
        _ = await feed.begin()
        #expect(feed.picturesWorkedOut == 1)
        #expect(display.shown.map(\.image.picture) == [MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)])
    }

    /// Each row changes at the wakeup, so a picture per source would touch the item three times.
    @Test func `a wakeup in which every row changes is one picture and one assignment`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let display = calm.display
        let provider = calm.provider
        let clock = calm.clock
        _ = await feed.begin()
        let second = Fix.at(1)
        let updates = await [
            provider.record(MeterSample.cpu(0.9, at: second)),
            provider.record(MeterSample.memory(0.3, pressure: .critical, at: second.addingTimeInterval(0.000_02))),
            provider.record(MeterSample.network(received: 0, sent: 0, at: second.addingTimeInterval(0.000_05))),
        ]
        clock.set(second.addingTimeInterval(0.01))
        for update in updates {
            await feed.take(update)
        }
        #expect(feed.picturesWorkedOut == 2)
        #expect(display.shown.count == 2)
        #expect(display.shown.last?.image.picture == MeterPicture(cpu: 4, memory: 4, network: 0, agents: 0))
    }

    @Test func `updates of other sources work nothing out`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let display = calm.display
        _ = await feed.begin()
        await feed.take(.sampled(MetricSample(source: "disk.io", time: Fix.at(1), readings: [:])))
        await feed.take(.factsChanged(MeterSources.network))
        #expect(feed.picturesWorkedOut == 1)
        #expect(display.shown.count == 1)
    }

    @Test func `the sampler is told to read the meter's sources every second while the meter can be seen`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let provider = calm.provider
        _ = await feed.begin()
        await calm.setVisibility(MeterVisibility(screensAreAwake: false))
        await calm.setVisibility(MeterVisibility())
        await calm.setVisibility(MeterVisibility(sessionIsActive: false))
        let watched = VitalsAttention(watched: [MeterSources.cpu, MeterSources.memory, MeterSources.network])
        #expect(await provider.attentions == [watched, .background, watched, .background])
    }

    @Test func `the same visibility again tells the sampler nothing`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let provider = calm.provider
        _ = await feed.begin()
        await calm.setVisibility(MeterVisibility())
        #expect(await provider.attentions.count == 1)
    }

    /// Spike S5 §6.7: while nobody can see the meter, the item is left alone; once it can be seen, it shows what the
    /// readings say now.
    @Test func `the item is left alone while the screens sleep, and shown when they wake`() async {
        let calm = await Self.calmFeed()
        let feed = calm.feed
        let display = calm.display
        let provider = calm.provider
        let clock = calm.clock
        _ = await feed.begin()
        await calm.setVisibility(MeterVisibility(screensAreAwake: false))
        for second in 1 ... 10 {
            let time = Fix.at(second * 5)
            let updates = await [
                provider.record(MeterSample.cpu(0.9, at: time)),
                provider.record(MeterSample.memory(0.61, pressure: .normal, at: time)),
                provider.record(MeterSample.network(received: 2000, sent: 7000, at: time)),
            ]
            clock.set(time.addingTimeInterval(0.01))
            for update in updates {
                await feed.take(update)
            }
        }
        #expect(display.shown.count == 1)
        feed.setVisibility(MeterVisibility())
        await feed.present()
        #expect(display.shown.count == 2)
        #expect(display.shown.last?.image.picture.rows[0] == 4)
    }

    /// Read every five seconds while nobody watched; seen again, the same reading still stands for now until the
    /// first read at one second comes, so a row does not go dark for a second.
    @Test func `a reading taken before the meter was seen again still stands for now`() async {
        let provider = ScriptedProvider()
        await provider.record(MeterSample.cpu(0.23, at: Fix.start))
        let since = Fix.at(1)
        let readAt4 = await MeterReadings.read(
            from: provider,
            watch: MeterWatch(isWatched: true, since: since),
            now: { Fix.at(4) }
        )
        #expect(readAt4.cpu.state(at: Fix.at(4)) == .value(0.23))
        // Read at one second, a reading four seconds old no longer stands for now.
        let watchedBefore = await MeterReadings.read(
            from: provider,
            watch: MeterWatch(isWatched: true, since: Fix.start),
            now: { Fix.at(4) }
        )
        #expect(watchedBefore.cpu.state(at: Fix.at(4)) == .noReading(nil))
    }

    @Test func `a source that has not answered leaves its row unlit`() async {
        let provider = ScriptedProvider(table: [:])
        await provider.record(MeterSample.cpu(0.9, at: Fix.start))
        let readings = await MeterReadings.read(from: provider, watch: .background, now: { Fix.start })
        #expect(readings.cpu.availability == .notAnsweredYet)
        #expect(readings.memoryPressure == .notReadYet)
        var quantizer = MeterQuantizer()
        #expect(quantizer.picture(for: readings) == MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0))
    }

    @Test func `the readings carry each metric's points, its source's gaps and the interval in force`() async throws {
        let provider = ScriptedProvider()
        await provider.record(MeterSample.memory(0.61, pressure: .warning, at: Fix.start))
        let gap = try #require(ObservationGap(from: Fix.at(1), to: Fix.at(2), reason: .sourceFailed))
        await provider.record(gap, of: MeterSources.memory)
        let readings = await MeterReadings.read(from: provider, watch: .background, now: { Fix.at(1) })
        #expect(readings.now == Fix.at(1))
        #expect(readings.memory.series.points == [VitalPoint(time: Fix.start, reading: .known(0.61))])
        #expect(readings.memory.series.gaps == [gap])
        #expect(readings.memory.series.readInterval == 5)
        // Pressure reads at warning, but a gap has started since: there is no reading now.
        #expect(readings.memoryPressure == .noReading)
    }
}
