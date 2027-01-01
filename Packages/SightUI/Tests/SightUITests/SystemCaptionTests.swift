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

    @Test func `a minute of usage cannot give the peak for a whole day`() {
        let day = CPUDetailSamples.detail(.last24Hours)
        let since = now.addingTimeInterval(-60)
        let local = VitalSeries(readInterval: nil, points: [VitalPoint(time: since, reading: .known(0.23))])
        let missing = MissingHistory(reason: .notRead, shown: .since(since))
        let short = SystemMetricLine(now: day.usage.now, history: local, note: ChartNote(missingHistory: missing))
        func peak(_ usage: SystemMetricLine, _ user: SystemMetricLine, _ system: SystemMetricLine) -> String? {
            let detail = CPUDetail(
                now: now, range: day.range, usage: usage, user: user, system: system, cores: day.cores,
                loadAverages: day.loadAverages, coreCount: day.coreCount, bootTime: day.bootTime, topUsers: nil
            )
            return CPUDetailModel(detail, formatter: formatter).history.peak
        }
        #expect(peak(short, day.user, day.system) == nil)
        #expect(peak(short, short, day.system) == nil)
        #expect(peak(short, short, short) == nil)
        #expect(peak(day.usage, day.user, short) == nil)
        #expect(peak(day.usage, day.user, day.system) != nil)
        let split = VitalSeries(readInterval: nil, points: [
            VitalPoint(time: day.window.start, reading: .known(0.6)),
            VitalPoint(time: now.addingTimeInterval(-30), reading: .unknown(.notReported)),
            VitalPoint(time: now, reading: .known(0.6)),
        ])
        #expect(peak(SystemMetricLine(now: day.usage.now, history: split), day.user, day.system) == nil)
    }

    @Test(.readsAccessibilityTree)
    @MainActor func `a missing CPU peak names no line in the chart or its reading`() {
        let day = CPUDetailSamples.detail(.last24Hours)
        let missing = MissingHistory(reason: .notRead, shown: .nothing)
        let usage = SystemMetricLine(now: day.usage.now, history: .empty, note: ChartNote(missingHistory: missing))
        let detail = CPUDetail(
            now: now, range: day.range, usage: usage, user: day.user, system: day.system, cores: day.cores,
            loadAverages: day.loadAverages, coreCount: day.coreCount, bootTime: day.bootTime, topUsers: nil
        )
        let model = CPUDetailModel(detail, formatter: formatter)
        #expect(model.history.peak == nil)
        #expect(model.history.caption == nil)
        let tree = AccessibilityTree(CPUDetailHistoryView(model: model))
        #expect(!tree.elements.contains { $0.words.contains("Sight couldn't read its history.") })
    }

    @Test(.readsAccessibilityTree)
    @MainActor func `only the short line is named, at its first drawn reading, beside a separate CPU peak`() {
        let day = CPUDetailSamples.detail(.last24Hours)
        let since = now.addingTimeInterval(-180)
        let failure = MissingHistory(reason: .notRead, shown: .since(since.addingTimeInterval(-120)))
        let system = SystemMetricLine(
            now: day.system.now,
            history: VitalSeries(readInterval: nil, points: [
                VitalPoint(time: since.addingTimeInterval(-60), reading: .unknown(.notReported)),
                VitalPoint(time: since, reading: .known(0.1)),
            ]),
            note: ChartNote(missingHistory: failure)
        )
        let detail = CPUDetail(
            now: now, range: day.range, usage: day.usage, user: day.user, system: system, cores: day.cores,
            loadAverages: day.loadAverages, coreCount: day.coreCount, bootTime: day.bootTime, topUsers: nil
        )
        let model = CPUDetailModel(detail, formatter: formatter)
        let words = "System: Sight couldn't read its history. Only readings since 9:59\u{202F}AM are shown."
        #expect(model.history.caption == words)
        #expect(model.history.peak == nil)
        let tree = AccessibilityTree(CPUDetailHistoryView(model: model))
        #expect(tree.elements.map(\.words).filter { $0.contains(words) } == ["AXStaticText | \(words)"])
    }

    @Test func `a partial history failure names the affected rate`() throws {
        let day = SystemSamples.overview(.last24Hours)
        let context = SystemPanelContext(overview: day, formatter: formatter)
        let rates = try #require(day.network)
        let failure = MissingHistory(reason: .notRead, shown: .lastHour)
        let sent = SystemMetricLine(rates.sent.now, note: ChartNote(missingHistory: failure))
        let panel = context.network(SystemNetworkPanel(received: rates.received, sent: sent))
        let caption = try #require(panel.caption)
        #expect(caption.contains(SystemText.sentKey))
        #expect(caption.contains(ChartText.historyNotRead))
        let empty = MissingHistory(reason: .notRead, shown: .nothing)
        let none = SystemMetricLine(now: rates.sent.now, history: .empty, note: ChartNote(missingHistory: empty))
        let missing = context.network(SystemNetworkPanel(received: rates.received, sent: none))
        #expect(missing.caption == "Sent: Sight couldn't read its history. No readings yet.")
        let other = context.network(SystemNetworkPanel(received: none, sent: rates.sent))
        #expect(other.caption == "Received: Sight couldn't read its history. No readings yet.")
        let both = context.network(SystemNetworkPanel(received: none, sent: none))
        #expect(both.caption == ChartText.historyNotReadNothingRead)
        #expect(context.network(rates).caption == nil)
    }

    @Test(.readsAccessibilityTree)
    @MainActor func `the panel reads the visible caption once and the peak stays with the rate that has data`() throws {
        let day = SystemSamples.overview(.last24Hours)
        let rates = try #require(day.network)
        let empty = MissingHistory(reason: .notRead, shown: .nothing)
        let none = SystemMetricLine(now: rates.sent.now, history: .empty, note: ChartNote(missingHistory: empty))
        let model = SystemPanelContext(overview: day, formatter: formatter)
            .network(SystemNetworkPanel(received: rates.received, sent: none))
        let tree = AccessibilityTree(SystemPanelView(
            model: model, range: day.range, window: day.window, caption: model.caption, onOpen: nil
        ))
        let words = "Sent: Sight couldn't read its history. No readings yet."
        #expect(tree.elements.map(\.words).filter { $0.contains(words) } == ["AXStaticText | \(words)"])
        #expect(model.chartSpoken.value.components(separatedBy: "highest").count == 2)
    }

    @Test func `different start dates name each rate`() throws {
        let day = SystemSamples.overview(.last24Hours)
        let rates = try #require(day.network)
        let first = ChartNote(recordedSince: now.addingTimeInterval(-1800))
        let second = ChartNote(recordedSince: now.addingTimeInterval(-600))
        let panel = SystemPanelContext(overview: day, formatter: formatter).network(SystemNetworkPanel(
            received: SystemMetricLine(rates.received.now, note: first),
            sent: SystemMetricLine(rates.sent.now, note: second)
        ))
        let caption = try #require(panel.caption)
        #expect(caption.contains(SystemText.receivedKey))
        #expect(caption.contains(SystemText.sentKey))
        #expect(caption.contains(formatter.clockTime(now.addingTimeInterval(-1800))))
        #expect(caption.contains(formatter.clockTime(now.addingTimeInterval(-600))))
    }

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
        let mixed = same + [model(.network, nil)].compactMap(\.self)
        #expect(SystemPanelModel.captions(of: mixed).shared == nil)
        #expect(SystemPanelModel.captions(of: mixed).own.count == 2)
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
