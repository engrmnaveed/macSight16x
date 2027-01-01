// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// What System's overview shows at one moment (B16), read from the provider, the feed's tails and charts, and its
/// lists (docs/engineering/views.md §11); the CPU detail's (B17) is read the same way (`cpuDetail(lines:)`).
///
/// - **A panel is `nil`** when its source is not in the provider's list (`VitalsWiring.sources()`): the source does not
///   exist here. One in the list that has not answered yet is drawn loading; one whose hardware is not on this Mac is
///   left out by the view; one that cannot read for another cause stays and says so. Sensors and GPU, whose sources
///   macOS does not document, are left out then too (`sensors(_:)`, `gpu(_:)`).
/// - **The value now, its state and a legend key** come from the sampler's own recent readings, judged at the interval
///   in force, and at the slower one for a reading taken before its source was watched (`SystemMetricLine.now`). The
///   chart draws `SystemChart`'s series over the range, with its note.
/// - **The lists** are `nil` with no per-process provider, not reported before its first pass and once that pass is
///   too old to stand for now (`SystemProcessLists.shown(at:)`).
/// - **Offline** is said once at the top while the network path reads not connected, since the first such reading after
///   one that was not, when the hour holds one.
/// - **Collecting** is said while some chart has a record and every record begins within the last hour, as the notes
///   say: Sight has read for less than an hour and holds nothing older (F7, empty).
struct SystemReadings {
    let provider: any VitalsProvider
    let now: Date
    let range: ChartRange
    let sources: Set<MetricSourceID>
    let capabilities: [MetricSourceID: SourceCapabilities]

    /// Whether each source is watched and since when (`AttentionBoard.watch(of:)`).
    let watches: [MetricSourceID: MeterWatch]

    /// The panels' lists and the table as shown at `now`, or `nil` with no per-process provider.
    let lists: SystemProcessLists?

    /// Whether the depth shows the power of the parts of the chip (`SystemRoute.showsPartPower(at:)`): it is watched
    /// only then.
    let showsPartPower: Bool

    /// How far back the value now reads: the minute a key draws and the slowest interval and its slack before it.
    func recentStart(of source: MetricSourceID) -> Date {
        let slowest = capabilities[source].map(SourceReader.slowest) ?? 0
        return now.addingTimeInterval(-(60 + slowest + VitalSeries.holdSlack + 1))
    }

    func reader(_ source: MetricSourceID, since: Date? = nil) -> SourceReader {
        let watch = watches[source] ?? .background
        return SourceReader(
            provider: provider,
            id: source,
            capabilities: capabilities[source],
            isWatched: watch.isWatched,
            watchedSince: watch.since,
            since: since ?? recentStart(of: source)
        )
    }

    /// A line's value now from its tail's recent readings, and the tail itself as `HistorySeries` takes it: its
    /// points from `from` on, its source's gaps and its rule, none dated after now. A line whose source the provider
    /// does not have cannot read.
    func line(_ line: SystemLine, tails: SystemTails, from: Date?) -> (now: VitalMetric, tail: HistoryTail) {
        guard sources.contains(line.source) else {
            return (VitalMetric(unit: line.unit, availability: .unavailable(nil), series: .empty), .empty)
        }
        let points = Array((tails.points[line] ?? []).prefix { $0.time <= now })
        let gaps = (tails.gaps[line.source] ?? []).filter { $0.from <= now }
        let recentStart = recentStart(of: line.source)
        let recent = reader(line.source).metric(
            line.name,
            line.unit,
            points: Array(points.drop { $0.time < recentStart }),
            gaps: gaps.filter { $0.to >= recentStart }
        )
        guard let capabilities = capabilities[line.source] else { return (recent, .empty) }
        let kept = from.map { start in Array(points.drop { $0.time < start }) } ?? points
        let series = VitalSeries(
            readInterval: recent.series.readInterval,
            points: kept.map(VitalsMapping.point),
            gaps: gaps
        )
        var tail = HistoryTail(series: series, rule: capabilities.rule)
        if from == nil, let previous = tails.preceding[line] {
            let watch = watches[line.source] ?? .background
            let watched = watch.isWatched && (watch.since ?? .distantFuture) <= previous.time
            if capabilities.rule.otherwise != nil || watched {
                tail.preceding = VitalsMapping.point(previous)
            }
        }
        return (recent, tail)
    }

    /// Where a line's tail begins now, as a working-out would take it (`SystemCharts.lineTails(_:tails:)`), read
    /// without making it; and how late after a window's start it may begin and still reach it
    /// (`HistoryTail.startTolerance`). A source that cannot read has no tail, though the sampler still holds what it
    /// read within the hour: else its chart, worked out from none, would be due again at every round.
    func tailStart(of line: SystemLine, tails: SystemTails) -> (start: SystemChart.TailStart, tolerance: TimeInterval) {
        guard sources.contains(line.source), let capabilities = capabilities[line.source], capabilities.isAvailable
        else {
            return (SystemChart.TailStart(reading: nil, record: nil), HistoryTail.empty.startTolerance)
        }
        let reading = tails.points[line]?.first.flatMap { $0.time <= now ? $0.time : nil }
        let gap = tails.gaps[line.source]?.filter { $0.from <= now }.map(\.from).min()
        let record = [reading, gap].compactMap(\.self).min()
        let tolerance = HistoryTail(series: .empty, rule: capabilities.rule).startTolerance
        return (SystemChart.TailStart(reading: reading, record: record), tolerance)
    }

    /// The overview, from each line as the chart draws it.
    func overview(lines: [SystemLine: SystemMetricLine]) async -> SystemOverview {
        let line = { (kind: SystemLine) in lines[kind] ?? .notAnswered(kind.unit) }
        return await SystemOverview(
            now: now,
            range: range,
            cpu: cpu(line(.cpuUsage)),
            memory: memory(line(.memoryShare)),
            network: sources.contains(NetworkMetrics.source)
                ? SystemNetworkPanel(received: line(.received), sent: line(.sent)) : nil,
            disk: disk(read: line(.diskRead), write: line(.diskWrite)),
            battery: battery(line(.batteryCharge)),
            sensors: sensors(line(.hottestTemperature)),
            gpu: gpu(line(.gpuUsage)),
            topUsers: lists.map(\.table),
            notices: notices(),
            isCollecting: isCollecting(lines)
        )
    }

    /// Whether Sight has read for less than an hour and holds nothing older (F7, empty): some line has a record, and
    /// every record begins within the last hour, as each chart's note says. A note that says the chart shows the last
    /// hour, or that says nothing (its record reaches the window's start, or the store has not answered yet), holds an
    /// hour or more; one that says the record begins at a time, or that history is missing and Sight has read since a
    /// time, begins then.
    func isCollecting(_ lines: [SystemLine: SystemMetricLine]) -> Bool {
        let hourAgo = now.addingTimeInterval(-SystemTails.hour)
        let window = range.window(endingAt: now)
        var begins: [Date] = []
        for metric in lines.values where !metric.history.points.isEmpty {
            let note = metric.note
            switch note.missingHistory?.shown {
            case .lastHour: begins.append(min(hourAgo, window.start))
            case let .since(time): begins.append(time)
            case .nothing: continue
            case nil: begins.append(note.recordedSince ?? window.start)
            }
        }
        return !begins.isEmpty && begins.allSatisfy { $0 > hourAgo }
    }

    // MARK: - Panels

    private func cpu(_ usage: SystemMetricLine) async -> SystemCPUPanel? {
        guard sources.contains(CPUFacts.source) else { return nil }
        let cpu = reader(CPUFacts.source)
        let load = await metric(cpu, MetricID(CPUMetric.loadOneMinute), .load, gaps: gaps(cpu))
        return SystemCPUPanel(usage: usage, load: load, users: lists.map(\.cpu))
    }

    private func memory(_ usage: SystemMetricLine) async -> SystemMemoryPanel? {
        guard sources.contains(MemoryFacts.source) else { return nil }
        let memory = reader(MemoryFacts.source)
        let pressure = await metric(memory, MetricID(MemoryMetric.pressure), .fraction, gaps: gaps(memory))
        guard !Task.isCancelled else { return nil }
        let installed: Observed<Int64> = switch await provider.facts(MemoryFacts.self) {
        case let .known(facts): .known(facts.physicalMemory)
        case let .unknown(reason): .unknown(reason)
        }
        return SystemMemoryPanel(
            usage: usage,
            installed: installed,
            pressure: VitalsMapping.memoryPressure(pressure.series, availability: pressure.availability, at: now),
            users: lists.map(\.memory)
        )
    }

    /// The startup volume's free space and size, as Glance's disk tile reads them, and the drives' read and write
    /// rates. Before the volumes are read the space has read nothing yet; with no startup volume among them, it cannot
    /// be read.
    private func disk(read: SystemMetricLine, write: SystemMetricLine) async -> SystemDiskPanel? {
        guard !Task.isCancelled, sources.contains(DiskSpaceMetrics.source) else { return nil }
        let space = reader(DiskSpaceMetrics.source)
        let availability = VitalsMapping.availability(of: DiskSpaceMetrics.available, in: space.capabilities)
        let panel = { (free: VitalMetric, total: Observed<Int64>) in
            SystemDiskPanel(free: free, total: total, read: read, write: write, users: lists.map(\.disk))
        }
        let empty = { (availability: VitalAvailability) in
            panel(VitalMetric(unit: .bytes, availability: availability, series: .empty), .unknown(.notReported))
        }
        guard availability == .available else { return empty(availability) }
        let startup: DiskVolume
        switch await provider.facts(DiskSpaceFacts.self) {
        case .unknown(.notReported):
            return empty(.available)
        case .unknown(.notCovered):
            return empty(.unavailable(nil))
        case let .known(facts):
            guard let volume = facts.volumes.first(where: { $0.isStartup == .known(true) }) else {
                return empty(.unavailable(nil))
            }
            startup = volume
        }
        let spaceGaps = await gaps(space)
        let free = await metric(
            space,
            MetricID(DiskSpaceMetrics.available, instance: startup.instance),
            .bytes,
            gaps: spaceGaps
        )
        let total = await metric(
            space,
            MetricID(DiskSpaceMetrics.total, instance: startup.instance),
            .bytes,
            gaps: spaceGaps
        )
        return panel(free, Self.bytes(Self.current(total, at: now)))
    }

    private func battery(_ charge: SystemMetricLine) async -> SystemBatteryPanel? {
        guard sources.contains(BatteryMetric.source) else { return nil }
        let battery = reader(BatteryMetric.source)
        let batteryGaps = await gaps(battery)
        let state = await metric(battery, MetricID(BatteryMetric.state), .fraction, gaps: batteryGaps)
        let timeLine: SystemBatteryLine
        switch Self.current(state, at: now).flatMap({ Int(exactly: $0) }).flatMap(BatteryState.init(rawValue:)) {
        case .onBattery:
            let left = await metric(battery, MetricID(BatteryMetric.timeToEmpty), .fraction, gaps: batteryGaps)
            timeLine = .timeLeft(Self.seconds(left, at: now))
        case .charging:
            let toFull = await metric(battery, MetricID(BatteryMetric.timeToFull), .fraction, gaps: batteryGaps)
            timeLine = .untilFull(Self.seconds(toFull, at: now))
        case .full, .notCharging, nil:
            timeLine = .none
        }
        return SystemBatteryPanel(charge: charge, timeLine: timeLine, users: lists.map(\.power))
    }

    // MARK: - Notices

    /// "This Mac is offline" while the network path reads not connected, since the first such reading after one that
    /// was not, when the hour holds one; otherwise since a time not known.
    private func notices() async -> [SystemNotice] {
        guard sources.contains(NetworkMetrics.source) else { return [] }
        let network = reader(NetworkMetrics.source)
        let connected = await metric(
            network,
            MetricID(NetworkMetrics.connectivity),
            .fraction,
            gaps: gaps(network)
        )
        let state = VitalsMapping.connectivity(connected.series, availability: connected.availability, at: now)
        guard !Task.isCancelled, state == .notConnected else { return [] }
        let hour = await provider.points(
            of: MetricID(NetworkMetrics.connectivity),
            since: now.addingTimeInterval(-SystemTails.hour)
        ).filter { $0.time <= now }
        let offline = Double(NetworkConnectivity.notConnected.rawValue)
        guard let last = hour.lastIndex(where: { $0.value != .known(offline) }), last + 1 < hour.endIndex else {
            return [.offline(since: nil)]
        }
        return [.offline(since: hour[last + 1].time)]
    }

    // MARK: - Values

    /// A source's gaps that started by now.
    func gaps(_ reader: SourceReader) async -> [ObservationGap] {
        guard !Task.isCancelled else { return [] }
        return await reader.gaps().filter { $0.from <= now }
    }

    /// A metric read from the provider with no point dated after now: an overview never uses a reading dated after
    /// its own "now", such as one of the next wakeup recorded while it is built.
    func metric(
        _ reader: SourceReader,
        _ metric: MetricID,
        _ unit: VitalUnit,
        gaps: [ObservationGap]
    ) async -> VitalMetric {
        guard !Task.isCancelled else { return VitalMetric(unit: unit, availability: .notAnsweredYet, series: .empty) }
        let points = await reader.points(metric).prefix { $0.time <= now }
        return reader.metric(metric.name, unit, points: Array(points), gaps: gaps)
    }

    /// A metric's reading now, when there is one that stands for now: recent, and no gap started since.
    static func current(_ metric: VitalMetric, at now: Date) -> Double? {
        guard case let .value(value) = metric.state(at: now) else { return nil }
        return value
    }

    /// A time in seconds when its reading stands for now; not known otherwise, as while the system estimates it.
    private static func seconds(_ metric: VitalMetric, at now: Date) -> Observed<TimeInterval> {
        guard let seconds = current(metric, at: now), seconds.isFinite, seconds >= 0 else {
            return .unknown(.notReported)
        }
        return .known(seconds)
    }

    /// A size in whole bytes, when there is one that can be right.
    static func bytes(_ value: Double?) -> Observed<Int64> {
        guard let value, value.isFinite, value >= 0, value < Double(Int64.max) else { return .unknown(.notReported) }
        return .known(Int64(value))
    }
}
