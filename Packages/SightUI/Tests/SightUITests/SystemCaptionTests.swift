// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a panel says under its chart and in its second line when a value is missing: the load average that cannot
/// be right, and the captions that are said once under the grid or under their own chart.
struct SystemCaptionTests {
    private let formatter = FixedRendering.formatter
    private let now = SystemSamples.now

    private func panel(_ kind: SystemPanelKind, _ overview: SystemOverview) throws -> SystemPanelModel {
        try #require(SystemPanelModel.make(kind, in: overview, formatter: formatter))
    }

    private func panels(_ overview: SystemOverview) -> [SystemPanelModel] {
        SystemPanelModel.all(in: overview, formatter: formatter)
    }

    // MARK: The load average, a value that cannot be right

    @Test func `a load that cannot be right or is not read is left out, never zero`() throws {
        let calm = try #require(SystemSamples.overview().cpu)
        let notRead = VitalMetric(unit: .load, availability: .notAnsweredYet, series: .empty)
        let negative = SystemSamples.recent(.load, -1)
        for load in [notRead, negative, SystemSamples.recent(.load, .nan)] {
            let cpu = SystemCPUPanel(usage: calm.usage, load: load, users: nil)
            let overview = SystemOverview(
                now: now, range: .lastHour, cpu: cpu, memory: nil, network: nil, disk: nil, battery: nil,
                topUsers: nil
            )
            let model = try panel(.cpu, overview)
            #expect(model.detail == nil)
        }
    }

    // MARK: Captions

    @Test func `a caption every chart shares is said once, under the grid`() {
        func model(_ kind: SystemPanelKind, _ caption: String?) -> SystemPanelModel? {
            let overview = SystemSamples.overview()
            guard var made = SystemPanelModel.make(kind, in: overview, formatter: formatter) else { return nil }
            made = SystemPanelModel(
                id: made.id,
                label: made.label,
                state: made.state,
                header: SystemPanelModel.Header(value: made.value),
                chart: SystemPanelModel.Chart(lines: made.lines, scale: made.scale),
                notes: SystemPanelModel.Notes(caption: caption),
                spoken: SystemPanelModel.Spoken(header: made.headerSpoken, chart: made.chartSpoken, audio: made.audio),
                users: nil
            )
            return made
        }
        let same = [model(.cpu, "Recorded since 9:52 AM"), model(.memory, "Recorded since 9:52 AM")].compactMap(\.self)
        #expect(SystemPanelModel.captions(of: same).shared == "Recorded since 9:52 AM")
        #expect(SystemPanelModel.captions(of: same).own.isEmpty)
        let different = [model(.cpu, "Recorded since 9:52 AM"), model(.memory, "Recorded since Dec 1")]
            .compactMap(\.self)
        #expect(SystemPanelModel.captions(of: different).shared == nil)
        #expect(SystemPanelModel.captions(of: different).own == [
            .cpu: "Recorded since 9:52 AM",
            .memory: "Recorded since Dec 1",
        ])
        let one = [model(.cpu, "Recorded since 9:52 AM"), model(.memory, nil)].compactMap(\.self)
        #expect(SystemPanelModel.captions(of: one).shared == nil)
        #expect(SystemPanelModel.captions(of: one).own == [.cpu: "Recorded since 9:52 AM"])
    }

    /// The words are worked out from the note and the moment each time, so a later moment says a later thing: the day
    /// after, "Recorded since 9:14 AM" is "Recorded since yesterday".
    @Test func `a caption is worked out from the moment it is given`() throws {
        let since = now.addingTimeInterval(-300)
        let line = SystemMetricLine(SystemSamples.recent(.fraction, 0.2), note: ChartNote(recordedSince: since))
        func caption(at moment: Date) throws -> String? {
            let cpu = SystemCPUPanel(usage: line, load: SystemSamples.recent(.load, 1), users: nil)
            let overview = SystemOverview(
                now: moment, range: .last24Hours, cpu: cpu, memory: nil, network: nil, disk: nil, battery: nil,
                topUsers: nil
            )
            return try panel(.cpu, overview).caption
        }
        let sameDay = try caption(at: now)
        let nextDay = try caption(at: now.addingTimeInterval(86400))
        #expect(sameDay == "Recorded since 9:57\u{202F}AM")
        #expect(nextDay == "Recorded since yesterday")
    }

    @Test func `the break sentence shows while any chart has a break and not before`() {
        #expect(!panels(SystemSamples.overview(.lastHour)).contains { $0.hasBreaks })
        let week = panels(SystemSamples.overview(.last7Days))
        #expect(week.filter { !$0.hasBreaks }.map(\.id) == [.sensors], "temperatures have only the last hour")
    }
}
