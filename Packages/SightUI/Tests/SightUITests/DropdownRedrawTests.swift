// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A dropdown in Glance is given a new model each second; each of its parts is built again only when what it shows
/// changes (docs/engineering/views.md §6.10): the chart when a pixel column does, its "now" stepped back to a whole
/// step and never past the true now; the header when its words do; each row when its values do; the top users when a
/// new pass comes.
@Suite(.serialized)
@MainActor
struct DropdownRedrawTests {
    static let formatter = VitalsFixture.formatter

    // MARK: The step

    @Test func `the step is the whole seconds in one pixel column of the hour`() {
        #expect(DropdownLayout.plotWidth == 290)
        #expect(ChartStep.columns(displayScale: 2) == 580)
        #expect(ChartStep.step(span: 3600, displayScale: 1) == 12)
        #expect(ChartStep.step(span: 3600, displayScale: 2) == 6)
        #expect(ChartStep.step(span: 3600, displayScale: 3) == 4)
        // Never less than a second, whatever the columns.
        #expect(ChartStep.step(span: 3600, columns: 100_000) == 1)
        #expect(ChartStep.step(span: 3600, columns: 0) == 3600)
    }

    /// Seeded moments over a year around the samples' day, with fractions of a second: the stepped now is a whole
    /// step, at or before now, and less than a step before it.
    @Test(arguments: [4, 6, 12, 7, 1] as [TimeInterval])
    func `the stepped now is never after now and never a whole step behind it`(step: TimeInterval) {
        var random = SplitMix64(seed: 0x57E9 &+ UInt64(step))
        for _ in 0 ..< 5000 {
            let now = VitalsFixture.now.addingTimeInterval((random.unit() - 0.5) * 365 * 86400)
            let stepped = ChartStep.stepped(now, by: step)
            #expect(stepped <= now)
            #expect(now.timeIntervalSince(stepped) < step)
            let steps = stepped.timeIntervalSinceReferenceDate / step
            #expect(steps == steps.rounded(), "\(stepped) is not a whole step")
        }
    }

    /// Every whole minute is a step at 1×, 2× and 3×: the samples' 10:02 is not moved, so the references are drawn
    /// from the same window as before, and the span's start reads the same minute.
    @Test func `a whole minute is a step`() {
        for scale in [1.0, 2.0, 3.0] {
            let step = ChartStep.step(span: 3600, displayScale: scale)
            for minute in 0 ..< 120 {
                let now = VitalsFixture.now.addingTimeInterval(Double(minute) * 60)
                #expect(ChartStep.stepped(now, by: step) == now)
                // A moment inside the minute steps back no further than its minute.
                let inside = now.addingTimeInterval(59.9)
                #expect(Self.formatter.clockTime(ChartStep.stepped(inside, by: step)) == Self.formatter.clockTime(now))
            }
        }
    }

    // MARK: The chart's picture

    /// The picture of a chart in a window stepped back on a display of a scale, as `VitalChart` makes it.
    static func picture(_ series: [ChartSeries], window: DateInterval, scale: CGFloat = 2) -> ChartPicture {
        ChartPicture(
            name: VitalsText.cpu,
            series: series,
            window: ChartStep.stepped(window, by: ChartStep.step(span: window.duration, displayScale: scale)),
            span: .lastHour,
            formatter: formatter
        )
    }

    static func cpuSeries(_ model: CPUDropdown) -> [ChartSeries] {
        [
            ChartSeries(label: DropdownText.user, metric: model.user, line: .solid),
            ChartSeries(label: DropdownText.system, metric: model.system, line: .dashed),
        ]
    }

    static func memorySeries(_ model: MemoryDropdown) -> [ChartSeries] {
        [
            ChartSeries(label: DropdownText.app, metric: model.app, line: .solid),
            ChartSeries(label: DropdownText.wired, metric: model.wired, line: .dashed),
            ChartSeries(label: DropdownText.compressed, metric: model.compressed, line: .dotted),
        ]
    }

    /// A line read every second up to half a minute after now (the clock was set back), at every moment of a minute
    /// and at 1×, 2× and 3×: the chart's window ends at or before the true now, and draws no reading after it.
    @Test func `the chart draws nothing dated after the true now`() {
        let later = LiveDropdown.metric(.fraction, from: -3660, through: 30) { LiveDropdown.share(1, $0, around: 0.3) }
        for tenth in 0 ..< 600 {
            let now = LiveDropdown.start.addingTimeInterval(Double(tenth) / 10)
            for scale in [1.0, 2.0, 3.0] {
                let picture = Self.picture(
                    [ChartSeries(label: DropdownText.user, metric: later, line: .solid)],
                    window: DropdownSpan.lastHour.window(endingAt: now),
                    scale: scale
                )
                #expect(picture.window.end <= now)
                #expect(picture.lines.allSatisfy { $0.readings.joined().allSatisfy { $0.time <= now } })
            }
        }
    }

    /// A minute of a live CPU dropdown, a model each second: the chart's picture is the same through a step of six
    /// seconds and changes with the step, so it changes about ten times, not sixty.
    @Test func `the chart's picture changes once a step, not once a second`() {
        let pictures = (0 ... 60).map { second in
            let model = LiveDropdown.cpu(at: second)
            return Self.picture(Self.cpuSeries(model), window: model.window)
        }
        for second in 1 ... 60 {
            let now = LiveDropdown.start.addingTimeInterval(Double(second) + LiveDropdown.lag)
            let previous = now.addingTimeInterval(-1)
            let sameStep = ChartStep.stepped(now, by: 6) == ChartStep.stepped(previous, by: 6)
            #expect((pictures[second] == pictures[second - 1]) == sameStep, "second \(second)")
        }
        #expect(Self.changes(pictures) == 10)
    }

    /// The picture's scale is the chart rule's, worked out from the lines it has already made.
    @Test func `the picture's scale is the chart rule's`() {
        for second in [0, 17, 45] {
            let model = LiveDropdown.memory(at: second)
            let picture = Self.picture(Self.memorySeries(model), window: model.window)
            let rule = SparklineScale.chart(by: Self.memorySeries(model).map(\.metric), in: picture.window)
            #expect(picture.scale == rule)
            #expect(picture.top == "12" && picture.title == "Last hour · GB")
        }
        let sample = DropdownSamples.memory
        #expect(Self.picture(Self.memorySeries(sample), window: sample.window).scale
            == SparklineScale.chart(by: Self.memorySeries(sample).map(\.metric), in: sample.window))
    }

    // MARK: Readouts

    /// A metric in each state a value can be in, with a long line of the hour before it.
    static let states: [(String, VitalMetric)] = {
        let now = VitalsFixture.now
        let hour = (0 ... 3600)
            .map { VitalPoint(time: now.addingTimeInterval(Double($0 - 3600)), reading: .known(0.2)) }
        let series = { (points: [VitalPoint], gaps: [ObservationGap]) in
            VitalSeries(readInterval: 1, points: points, gaps: gaps)
        }
        let gap = ObservationGap(from: now.addingTimeInterval(-0.5), to: now, reason: .sourceFailed).map { [$0] } ?? []
        let stale = Array(hour.prefix(3590))
        return [
            ("a value", VitalMetric(unit: .fraction, availability: .available, series: series(hour, []))),
            ("a value too old", VitalMetric(unit: .fraction, availability: .available, series: series(stale, []))),
            ("inside a gap", VitalMetric(unit: .fraction, availability: .available, series: series(hour, gap))),
            ("not read yet", VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty)),
            ("nothing read", VitalMetric(unit: .fraction, availability: .available, series: .empty)),
            ("unavailable", VitalMetric(unit: .fraction, availability: .unavailable(.notOnThisMac), series: .empty)),
            ("cannot be right", VitalMetric(unit: .fraction, availability: .available, series: series(
                hour + [VitalPoint(time: now.addingTimeInterval(0.2), reading: .known(1.7))], []
            ))),
            ("no reading", VitalMetric(unit: .load, availability: .available, series: series(
                [VitalPoint(time: now.addingTimeInterval(-1), reading: .unknown(.notReported))], []
            ))),
            ("not covered", VitalMetric(unit: .memoryBytes, availability: .available, series: series(
                [VitalPoint(time: now.addingTimeInterval(-1), reading: .unknown(.notCovered))], []
            ))),
        ]
    }()

    /// The rows read a value from its current point alone: they draw, read and help as the full readout does.
    @Test func `a dropdown's value draws and reads as the full readout does`() {
        let now = VitalsFixture.now.addingTimeInterval(0.5)
        for (name, metric) in Self.states {
            let full = VitalReadout(
                metric: metric,
                window: DropdownSpan.lastHour.window(endingAt: now),
                scale: .fraction,
                formatter: Self.formatter
            )
            let value = VitalReadout.dropdownValue(metric, at: now, formatter: Self.formatter)
            #expect(value == full.withoutTrend, "\(name)")
            #expect(value.trend == nil, "\(name)")
        }
    }

    // MARK: Builds

    /// The parts built at each update, as the views are given one after another to one renderer, which keeps its views
    /// as a window does: the first view is drawn, then each one after it is an update.
    static func updates(_ views: [AnyView]) -> [Set<DropdownBuilds.Part>] {
        let builds = DropdownBuilds()
        let frame = { (view: AnyView) in
            AnyView(DropdownPreviewFrame(scheme: .dark) { view }.environment(\.dropdownBuilds, builds))
        }
        let renderer = HostedProcess.renderer(of: frame(views[0]))
        renderer.scale = 2
        _ = renderer.cgImage
        return views.dropFirst().map { view in
            let before = builds.counts
            renderer.content = frame(view)
            _ = renderer.cgImage
            return Set(builds.counts.filter { before[$0.key, default: 0] != $0.value }.keys)
        }
    }

    /// How often a run of updates is drawn at most before a part that is built without need counts as a fault.
    static let passes = 10

    /// Draws the views as updates and checks the parts each one built against the parts whose inputs changed in it,
    /// worked out here from the models (`changed`), leaving out the dropdown's own view. The two are the same at every
    /// update: a part whose input changed is built again, and no other is.
    ///
    /// The second half holds once SwiftUI has settled. In a new process it works out in the background how the values
    /// of each type are compared, and until it has, every part counts as changed and is built at every update (seen on
    /// macOS 27.2). So the updates are drawn again, from the first, until a pass builds nothing without need, and
    /// after each that does, that work gets its turn, however busy the machine is (`SpareTime`). A part that is built
    /// without need for a reason of its own is built so in every pass, at however few updates, and fails.
    static func check(_ views: [AnyView], changed: [Set<DropdownBuilds.Part>]) {
        let names = { (parts: Set<DropdownBuilds.Part>) in parts.map(\.rawValue).sorted() }
        var spare: [String] = []
        for _ in 1 ... passes {
            spare = []
            var isMissing = false
            for (index, (all, inputs)) in zip(updates(views), changed).enumerated() {
                let built = all.subtracting([.dropdown])
                let missing = inputs.subtracting(built)
                if !missing.isEmpty {
                    isMissing = true
                    Issue.record("update \(index + 1) did not build \(names(missing)), whose inputs changed")
                }
                let unneeded = built.subtracting(inputs)
                if !unneeded.isEmpty {
                    spare.append("update \(index + 1) built \(names(unneeded))")
                }
            }
            if isMissing || spare.isEmpty {
                return
            }
            SpareTime.wait()
        }
        Issue.record("in each of \(passes) passes a part was built whose inputs did not change, last: \(spare)")
    }

    /// The parts whose inputs changed at each update.
    static func changed(
        _ count: Int,
        _ inputs: [(DropdownBuilds.Part, (Int) -> AnyHashable)]
    ) -> [Set<DropdownBuilds.Part>] {
        (1 ..< count).map { index in
            Set(inputs.filter { $0.1(index) != $0.1(index - 1) }.map(\.0))
        }
    }

    /// How many times a sequence of values changes from one to the next.
    static func changes(_ values: [some Equatable]) -> Int {
        zip(values, values.dropFirst()).count { $0 != $1 }
    }

    /// A minute of the live CPU dropdown, a model a second: each update builds the parts whose inputs changed in it,
    /// worked out here from the models, and no other. Over the minute the chart changes ten times, once a step, the
    /// load averages twelve, the top users thirty, once a pass; the cores, the user and system row and the header
    /// change with the readings, every second here.
    @Test func `over a minute each part of the CPU dropdown is built only when what it shows changes`() {
        let models = (0 ... 60).map(LiveDropdown.cpu(at:))
        let views = models.map { AnyView(MetricDropdownView(.cpu($0), onBack: {})) }
        let value = { (metric: VitalMetric, model: CPUDropdown) in
            VitalReadout.dropdownValue(metric, at: model.now, formatter: Self.formatter)
        }
        let changed = Self.changed(models.count, [
            (.chart, { AnyHashable(Self.picture(Self.cpuSeries(models[$0]), window: models[$0].window)) }),
            (.header, { AnyHashable(value(models[$0].usage, models[$0])) }),
            (.cores, { index in AnyHashable(models[index].cores.map { $0.currentValue(at: models[index].now) }) }),
            (.userAndSystem, { index in
                let model = models[index]
                return AnyHashable(Pair(
                    [value(model.user, model), value(model.system, model)],
                    [model.user, model.system].compactMap { $0.currentValue(at: model.now) }
                ))
            }),
            (.loadAndUptime, { index in AnyHashable(models[index].loadAverages.map { value($0, models[index]) }) }),
            (.topUsers, { AnyHashable(Pair(models[$0].topUsers, models[$0].topUsersWhole)) }),
        ])
        Self.check(views, changed: changed)
        #expect(changed.count { $0.contains(.chart) } == 10)
        #expect(changed.count { $0.contains(.loadAndUptime) } == 12)
        #expect(changed.count { $0.contains(.topUsers) } == 30)
    }

    /// The same for the memory dropdown, whose header and rows change only when a figure's words do, and whose pressure
    /// does not change at all.
    @Test func `over a minute each part of the memory dropdown is built only when what it shows changes`() {
        let models = (0 ... 60).map(LiveDropdown.memory(at:))
        let views = models.map { AnyView(MetricDropdownView(.memory($0), onBack: {})) }
        let value = { (metric: VitalMetric, model: MemoryDropdown) in
            VitalReadout.dropdownValue(metric, at: model.now, formatter: Self.formatter)
        }
        let changed = Self.changed(models.count, [
            (.chart, { AnyHashable(Self.picture(Self.memorySeries(models[$0]), window: models[$0].window)) }),
            (
                .header,
                { AnyHashable(Pair(value(models[$0].usedShare, models[$0]), models[$0].detail(Self.formatter))) }
            ),
            (.parts, { index in
                AnyHashable([models[index].app, models[index].wired, models[index].compressed].map {
                    value($0, models[index])
                })
            }),
            (.partsBar, { index in
                AnyHashable(Pair(
                    models[index].barShares() ?? [],
                    DropdownSpoken.memoryBar(models[index], formatter: Self.formatter)
                ))
            }),
            (.pressure, { AnyHashable(models[$0].pressure) }),
            (.topUsers, { AnyHashable(Pair(models[$0].topUsers, models[$0].topUsersWhole)) }),
        ])
        Self.check(views, changed: changed)
        #expect(changed.count { $0.contains(.chart) } <= 10)
        #expect(changed.count { $0.contains(.pressure) } == 0)
        #expect(changed.count { $0.contains(.topUsers) } == 30)
    }

    /// The same model again and again: the dropdown is given it, and no part is built again.
    @Test func `the same model again builds no part again`() {
        let model = LiveDropdown.cpu(at: 3)
        let views = Array(repeating: AnyView(CPUDropdownView(model)), count: 8)
        Self.check(views, changed: Array(repeating: [], count: views.count - 1))
    }
}

extension DropdownRedrawTests {
    /// Two inputs of a part, compared together.
    struct Pair<First: Hashable, Second: Hashable>: Hashable {
        let first: First
        let second: Second

        init(_ first: First, _ second: Second) {
            self.first = first
            self.second = second
        }
    }
}
