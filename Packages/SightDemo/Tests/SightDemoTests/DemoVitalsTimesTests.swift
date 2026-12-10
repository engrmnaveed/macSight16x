// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// What a screen reads when the clock, or the date it asks from, falls between two reads, or is not a number.
struct DemoVitalsTimesTests {
    static let usage = MetricID(CPUMetric.usage)

    @Test(arguments: [-0.5, 0.5, 1.5])
    func `with the clock between two reads the points are those the clock has reached and not yet an hour old`(
        shift: TimeInterval
    ) async {
        let clockTime = Day.now.addingTimeInterval(shift)
        let (provider, _) = Hour.provider(at: clockTime)
        for source in Hour.intervals.keys {
            for metric in await Hour.atNow.metrics(of: source) {
                let whole = await Hour.atNow.points(of: metric, since: .distantPast)
                let expected = whole.filter { $0.time <= clockTime && clockTime.timeIntervalSince($0.time) < 3600 }
                let points = await provider.points(of: metric, since: .distantPast)
                #expect(points == expected, "\(metric.name.text) with the clock \(shift) s from now")
                #expect(await provider.latest(of: metric) == expected.last)
            }
        }
        // Just before now, the newest cpu read is the one at 10:01:59, not the one at 10:02 that is yet to come.
        if shift < 0 {
            #expect(await provider.latestSample(of: "cpu")?.time == Day.at(10, 1, 59))
        }
    }

    @Test(arguments: [-10.5, -10.0, -9.5, -0.5])
    func `points since a date between two reads start at the first read after it`(shift: TimeInterval) async {
        let since = Day.now.addingTimeInterval(shift)
        for source in Hour.intervals.keys {
            for metric in await Hour.atNow.metrics(of: source) {
                let whole = await Hour.atNow.points(of: metric, since: .distantPast)
                let points = await Hour.atNow.points(of: metric, since: since)
                #expect(points == whole.filter { $0.time >= since }, "\(metric.name.text) since \(shift) s from now")
            }
        }
        let first = await Hour.atNow.points(of: Self.usage, since: since).first
        #expect(first?.time == Day.now.addingTimeInterval(shift.rounded(.up)))
    }

    @Test func `a date that is infinite is before every point or after every one`() async {
        let whole = await Hour.atNow.points(of: Self.usage, since: .distantPast)
        let early = Date(timeIntervalSinceReferenceDate: -.infinity)
        let late = Date(timeIntervalSinceReferenceDate: .infinity)
        #expect(await Hour.atNow.points(of: Self.usage, since: early) == whole)
        #expect(await Hour.atNow.points(of: Self.usage, since: late).isEmpty)
    }

    @Test func `a time that is not a number asks for nothing, and does not stop the program`() async {
        // A trap ends the process, so the checks run in a process of their own.
        await #expect(processExitsWith: .success) {
            let nan = Date(timeIntervalSinceReferenceDate: .nan)
            let usage = MetricID(CPUMetric.usage)
            #expect(await Hour.atNow.points(of: usage, since: nan).isEmpty)
            #expect(await Hour.atNow.gaps(of: "cpu", since: nan).isEmpty)

            // A clock that is not a number reads nothing, and one that is infinitely early or late is outside the hour.
            let early = Date(timeIntervalSinceReferenceDate: -.infinity)
            let late = Date(timeIntervalSinceReferenceDate: .infinity)
            for time in [nan, early, late] {
                let (provider, clock) = Hour.provider(at: time)
                #expect(await provider.latest(of: usage) == nil)
                #expect(await provider.latestSample(of: "cpu") == nil)
                #expect(await provider.points(of: usage, since: .distantPast).isEmpty)
                let stream = await provider.updates()
                clock.finish()
                #expect(await collect(stream).compactMap(\.sample).isEmpty)
            }
        }
    }

    @Test func `a clock that starts infinitely early gives the whole hour once it is moved to now`() async {
        // A trap ends the process, so the checks run in a process of their own.
        await #expect(processExitsWith: .success) {
            let (provider, clock) = Hour.provider(at: Date(timeIntervalSinceReferenceDate: -.infinity))
            let stream = await provider.updates()
            clock.advance(to: Day.now)
            clock.finish()
            let samples = await collect(stream).compactMap(\.sample)
            #expect(samples.count >= DemoVitalsProvider.updateBufferLimit)
            #expect(samples.last?.time == Day.now)
            let usage = MetricID(CPUMetric.usage)
            #expect(await provider.points(of: usage, since: .distantPast).count == Hour.seconds)
        }
    }
}
