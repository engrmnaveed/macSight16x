// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// A dropdown updated in place draws what a dropdown drawn afresh from the same model draws (docs/engineering/
/// views.md §6.10): a part that is not built again must not keep a state, a color or a width that has changed. Each
/// step gives one renderer the next model and appearance, as Glance does, and compares its image with a new renderer's
/// image of the same model and appearance, within the references' tolerance. The steps move values into every state a
/// value can be in and back, the top users into not reported and unavailable, memory's pressure through its states,
/// and Increase Contrast and the theme on and off, some of them with nothing else changing.
@Suite(.serialized)
@MainActor
struct DropdownUpdateTests {
    /// One step: a model, and the appearance it is drawn in.
    struct Step {
        let dropdown: MetricDropdown
        let scheme: ColorScheme
        let increasedContrast: Bool
    }

    /// The states a metric is put in.
    enum State {
        /// As read.
        case value
        /// Inside a gap that began after its newest reading.
        case noReading
        /// Its source has not answered yet.
        case notReadYet
        /// Its source cannot read it on this Mac.
        case unavailable
    }

    /// A metric put in a state at a moment.
    static func metric(_ metric: VitalMetric, _ state: State, at now: Date) -> VitalMetric {
        switch state {
        case .value:
            return metric
        case .noReading:
            let newest = metric.series.points.last?.time ?? now
            let gap = ObservationGap(
                from: newest.addingTimeInterval(0.1),
                to: now.addingTimeInterval(1),
                reason: .sourceFailed
            )
            return VitalMetric(
                unit: metric.unit,
                availability: metric.availability,
                series: VitalSeries(
                    readInterval: metric.series.readInterval,
                    points: metric.series.points,
                    gaps: metric.series.gaps + (gap.map { [$0] } ?? [])
                )
            )
        case .notReadYet:
            return VitalMetric(unit: metric.unit, availability: .notAnsweredYet, series: .empty)
        case .unavailable:
            return VitalMetric(unit: metric.unit, availability: .unavailable(.notSupportedBySystem), series: .empty)
        }
    }

    /// The live CPU dropdown at a second, every metric in a state, with a list, `later` seconds on.
    static func cpu(
        at second: Int,
        _ state: State,
        users: Observed<ProcessList>? = nil,
        later: TimeInterval = 0
    ) -> MetricDropdown {
        let model = LiveDropdown.cpu(at: second)
        let now = model.now.addingTimeInterval(later)
        let put = { (metric: VitalMetric) in Self.metric(metric, state, at: now) }
        return .cpu(CPUDropdown(
            usage: put(model.usage),
            user: put(model.user),
            system: put(model.system),
            cores: model.cores.map(put),
            loadAverages: model.loadAverages.map(put),
            coreCount: model.coreCount,
            bootTime: model.bootTime,
            topUsers: users ?? model.topUsers,
            topUsersTime: users == nil ? model.topUsersTime : nil,
            now: now
        ))
    }

    /// The live memory dropdown at a second, every metric in a state, with a pressure and a list, `later` seconds on.
    static func memory(
        at second: Int,
        _ state: State,
        pressure: MemoryPressureState,
        users: Observed<ProcessList>? = nil,
        later: TimeInterval = 0
    ) -> MetricDropdown {
        let model = LiveDropdown.memory(at: second)
        let now = model.now.addingTimeInterval(later)
        let put = { (metric: VitalMetric) in Self.metric(metric, state, at: now) }
        return .memory(MemoryDropdown(
            usedShare: put(model.usedShare),
            used: put(model.used),
            app: put(model.app),
            wired: put(model.wired),
            compressed: put(model.compressed),
            swapUsed: put(model.swapUsed),
            swapTotal: put(model.swapTotal),
            pressure: pressure,
            installed: model.installed,
            topUsers: users ?? model.topUsers,
            topUsersTime: users == nil ? model.topUsersTime : nil,
            now: now
        ))
    }

    /// A step's view, as both renderers draw it.
    static func view(_ step: Step) -> some View {
        DropdownPreviewFrame(scheme: step.scheme) {
            MetricDropdownView(step.dropdown, onBack: {})
                .environment(\.sightIncreasedContrast, step.increasedContrast)
        }
    }

    /// Gives one renderer each step in turn and checks each image against a new renderer's of the same step.
    static func check(_ steps: [Step], _ name: String) throws {
        let renderer = HostedProcess.renderer(of: view(steps[0]))
        renderer.scale = ReferenceImages.scale
        for (index, step) in steps.enumerated() {
            renderer.content = view(step)
            let updated = try #require(renderer.cgImage)
            let fresh = try ReferenceImages.image(of: view(step), drawing: .gpu)
            let comparison = Comparison(fresh, updated)
            #expect(comparison.matches, "\(name), step \(index + 1): updated in place, \(comparison.summary)")
        }
    }

    @Test func `the CPU dropdown updated in place draws as one drawn afresh`() throws {
        let dark = ColorScheme.dark
        let light = ColorScheme.light
        try Self.check([
            Step(dropdown: Self.cpu(at: 0, .value), scheme: dark, increasedContrast: false),
            // The chart's picture is the same a second on: only Increase Contrast changes what it draws.
            Step(dropdown: Self.cpu(at: 1, .value), scheme: dark, increasedContrast: true),
            Step(dropdown: Self.cpu(at: 1, .noReading), scheme: dark, increasedContrast: true),
            Step(
                dropdown: Self.cpu(at: 1, .notReadYet, users: .unknown(.notReported)),
                scheme: light,
                increasedContrast: true
            ),
            Step(
                dropdown: Self.cpu(at: 1, .unavailable, users: .unknown(.notCovered)),
                scheme: light,
                increasedContrast: false
            ),
            // Every reading too old to stand for now.
            Step(dropdown: Self.cpu(at: 2, .value, later: 30), scheme: light, increasedContrast: false),
            Step(dropdown: Self.cpu(at: 2, .value), scheme: dark, increasedContrast: false),
            // The same model: only the theme and Increase Contrast change.
            Step(dropdown: Self.cpu(at: 2, .value), scheme: light, increasedContrast: true),
            Step(dropdown: Self.cpu(at: 2, .value), scheme: light, increasedContrast: false),
        ], "CPU")
    }

    @Test func `the memory dropdown updated in place draws as one drawn afresh`() throws {
        let dark = ColorScheme.dark
        let light = ColorScheme.light
        try Self.check([
            Step(dropdown: Self.memory(at: 0, .value, pressure: .normal), scheme: dark, increasedContrast: false),
            // The pressure through its states without a level, with nothing else changing.
            Step(dropdown: Self.memory(at: 0, .value, pressure: .notReadYet), scheme: dark, increasedContrast: false),
            Step(
                dropdown: Self.memory(at: 0, .value, pressure: .unavailable(nil)),
                scheme: dark,
                increasedContrast: false
            ),
            Step(dropdown: Self.memory(at: 0, .value, pressure: .noReading), scheme: dark, increasedContrast: false),
            Step(dropdown: Self.memory(at: 1, .noReading, pressure: .elevated), scheme: light, increasedContrast: true),
            Step(
                dropdown: Self.memory(at: 1, .notReadYet, pressure: .notReadYet, users: .unknown(.notReported)),
                scheme: light,
                increasedContrast: true
            ),
            Step(
                dropdown: Self.memory(at: 1, .unavailable, pressure: .high, users: .unknown(.notCovered)),
                scheme: dark,
                increasedContrast: false
            ),
            Step(
                dropdown: Self.memory(at: 2, .value, pressure: .normal, later: 30),
                scheme: dark,
                increasedContrast: true
            ),
            Step(dropdown: Self.memory(at: 2, .value, pressure: .normal), scheme: light, increasedContrast: true),
            Step(dropdown: Self.memory(at: 2, .value, pressure: .normal), scheme: light, increasedContrast: false),
        ], "memory")
    }
}
