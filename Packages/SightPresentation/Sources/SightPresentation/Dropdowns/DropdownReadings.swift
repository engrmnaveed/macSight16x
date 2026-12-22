// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Which metric dropdown Glance shows (A7): CPU and memory for now; network, disk and battery follow in their own
/// pull requests of M1-12's second part.
public enum DropdownKind: String, Sendable, Hashable, CaseIterable {
    /// A7a.
    case cpu
    /// A7b.
    case memory

    /// The dropdown a strip's tile opens, or `nil` for a tile that has none yet.
    public init?(tile: GlanceVitalsTile.Kind) {
        switch tile {
        case .cpu: self = .cpu
        case .memory: self = .memory
        case .network, .battery, .disk: return nil
        }
    }

    /// The strip's tiles that open a dropdown, which are the ones Glance makes buttons of (views.md §6.11).
    public static let tiles = Set(GlanceVitalsTile.Kind.allCases.filter { DropdownKind(tile: $0) != nil })

    /// The source its values come from.
    var source: MetricSourceID {
        switch self {
        case .cpu: CPUFacts.source
        case .memory: MemoryFacts.source
        }
    }

    /// What Glance claims on the attention board while it shows: its source and the process list it shows, and the
    /// strip's sources, so the strip it goes back to finds its fourth tile's source read at its watched rule.
    func claim(keeping strip: Set<MetricSourceID>) -> AttentionBoard.Claim {
        AttentionBoard.Claim(sources: strip.union([source]), processes: true)
    }

    /// Its chart's lines, which are read for the hour once and then only for what is new.
    var lines: [MetricID] {
        switch self {
        case .cpu: [MetricID(CPUMetric.user), MetricID(CPUMetric.system)]
        case .memory: [MetricID(MemoryMetric.app), MetricID(MemoryMetric.wired), MetricID(MemoryMetric.compressed)]
        }
    }
}

/// The sampler's hour of a dropdown's chart lines, as Glance's feed keeps them while the dropdown shows, after the
/// pattern of System's (`SystemTails`): the hour is read once, when the dropdown is shown, then at each build only the
/// points at or after the newest one kept, each replacing those kept at or after its time as the sampler's ring does,
/// and points older than the hour and a minute (`kept`) are let go. When the sampler's newest point of a line is older
/// than the newest kept, the Mac's clock was set back and the sampler dropped what it held from the time that repeats:
/// the hour is read again.
struct DropdownTails: Sendable {
    /// How far back a line's points are kept: the hour and a minute before it. A dropdown's chart draws the hour up to
    /// "now" stepped back by up to one pixel column (12 seconds at 1×, `ChartStep` in `SightUI`, views.md §6.10), so
    /// its left edge lies up to a step before the hour; the minute keeps a reading before that edge for the line to
    /// start from, and keeps the line's first points the same from one second to the next, so the chart is not drawn
    /// again each second as the oldest point falls away.
    static let kept: TimeInterval = SystemTails.hour + 60

    /// The dropdown whose lines these are.
    let kind: DropdownKind

    /// Each line's points, oldest first.
    private(set) var points: [MetricID: [MetricPoint]] = [:]

    /// The hour of each of a dropdown's lines, and the minute before it, read whole from a provider. The sampler
    /// itself holds an hour, so the minute fills while the dropdown shows.
    static func hour(of kind: DropdownKind, from provider: any VitalsProvider, now: Date) async -> DropdownTails {
        var tails = DropdownTails(kind: kind)
        let since = now.addingTimeInterval(-kept)
        for line in kind.lines {
            tails.points[line] = await provider.points(of: line, since: since)
        }
        return tails
    }

    /// These tails with the points read since the newest of each line and what is older than `kept` dropped; or `nil`
    /// when the sampler's newest point of a line is older than the newest kept, so the hour must be read again.
    func updated(from provider: any VitalsProvider, now: Date) async -> DropdownTails? {
        var next = self
        let since = now.addingTimeInterval(-Self.kept)
        for line in kind.lines {
            let kept = points[line] ?? []
            let new = await provider.points(of: line, since: kept.last?.time ?? since)
            // Asked from the newest kept point on, the sampler gives at least that point while it holds it, so nothing
            // at all means its newest point is older.
            if !kept.isEmpty, new.isEmpty {
                return nil
            }
            next.points[line] = SystemTails.merged(kept, new, since: since)
        }
        return next
    }
}

/// What a CPU or memory dropdown shows at one moment (A7a, A7b), read from the provider and the feed's tails
/// (docs/engineering/views.md §6.7).
///
/// - **The chart's lines** are the tails' hour, with the source's gaps of the hour.
/// - **What is shown now** (the header's value, the cores, the load averages, used memory, swap and the pressure) comes
///   from the sampler's recent readings: a minute, and the source's slowest interval and slack before it.
/// - **Each reading is judged** at the interval in force, or at the slower one for a reading taken before its source
///   was last set to be watched (`watch`, the attention board's time), so a value does not flash "No reading" as the
///   dropdown opens.
/// - **Facts** (the core count, the boot time, installed memory) are unknown until read.
/// - **Nothing dated after "now"** is used: every point and gap is cut at it, and a core whose only readings are after
///   it is not one yet.
/// - **The top users** are given, made by the feed from the latest pass (`DropdownProcessList`).
struct DropdownReadings {
    let provider: any VitalsProvider
    let now: Date
    let capabilities: [MetricSourceID: SourceCapabilities]

    /// Whether the dropdown's source is watched, and since when.
    let watch: MeterWatch

    /// The chart's lines.
    let tails: DropdownTails

    /// The top users, or why there are none.
    let topUsers: Observed<ProcessList>

    /// When the pass the top users come from was taken, or `nil` with no list: their bars compare with the Mac's figure
    /// at that moment, so they change with the list and not every second.
    var topUsersTime: Date?

    /// The dropdown the tails are for.
    func model() async -> MetricDropdown {
        switch tails.kind {
        case .cpu: await .cpu(cpu())
        case .memory: await .memory(memory())
        }
    }

    // MARK: - CPU

    /// The load averages' metrics, in the order the dropdown shows them.
    static let loadAverages = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]

    func cpu() async -> CPUDropdown {
        let source = CPUFacts.source
        let gaps = await hourGaps(of: source)
        var loads: [VitalMetric] = []
        for name in Self.loadAverages {
            await loads.append(recent(MetricID(name), .load, gaps: gaps))
        }
        let facts = await provider.facts(CPUFacts.self)
        return await CPUDropdown(
            usage: recent(MetricID(CPUMetric.usage), .fraction, gaps: gaps),
            user: line(MetricID(CPUMetric.user), .fraction, gaps: gaps),
            system: line(MetricID(CPUMetric.system), .fraction, gaps: gaps),
            cores: cores(gaps: gaps),
            loadAverages: loads,
            coreCount: Self.fact(facts, \.logicalCores),
            bootTime: Self.fact(facts, \.bootTime),
            topUsers: topUsers,
            topUsersTime: topUsersTime,
            now: now
        )
    }

    /// Each core's usage the sampler has read in the last hour by now, in the kernel's order, at most as many as a
    /// bar can be drawn for, each from its recent readings: a core not read lately keeps its place and has no reading.
    /// A core whose only readings are dated after now is not one yet. Before any core is read there are none.
    private func cores(gaps: [ObservationGap]) async -> [VitalMetric] {
        let indices = await provider.metrics(of: CPUFacts.source).compactMap { metric -> Int? in
            guard metric.name == CPUMetric.coreUsage, case let .index(index)? = metric.instance, index >= 0 else {
                return nil
            }
            return index
        }
        var cores: [VitalMetric] = []
        for index in indices.sorted() {
            guard cores.count < CPUDetail.maximumCores else { break }
            let core = MetricID(CPUMetric.coreUsage, instance: .index(index))
            let points = await recentPoints(core)
            if points.isEmpty {
                let hour = await provider.points(of: core, since: now.addingTimeInterval(-SystemTails.hour))
                guard let first = hour.first, first.time <= now else { continue }
            }
            cores.append(reader().metric(core.name, .fraction, points: points, gaps: recentGaps(gaps)))
        }
        return cores
    }

    // MARK: - Memory

    func memory() async -> MemoryDropdown {
        let source = MemoryFacts.source
        let gaps = await hourGaps(of: source)
        let pressure = await recent(MetricID(MemoryMetric.pressure), .fraction, gaps: gaps)
        let installed: Observed<Int64> = switch await provider.facts(MemoryFacts.self) {
        case let .known(facts): .known(facts.physicalMemory)
        case let .unknown(reason): .unknown(reason)
        }
        return await MemoryDropdown(
            usedShare: recent(MetricID(MemoryMetric.usedShare), .fraction, gaps: gaps),
            used: recent(MetricID(MemoryMetric.used), .memoryBytes, gaps: gaps),
            app: line(MetricID(MemoryMetric.app), .memoryBytes, gaps: gaps),
            wired: line(MetricID(MemoryMetric.wired), .memoryBytes, gaps: gaps),
            compressed: line(MetricID(MemoryMetric.compressed), .memoryBytes, gaps: gaps),
            swapUsed: recent(MetricID(MemoryMetric.swapUsed), .memoryBytes, gaps: gaps),
            swapTotal: recent(MetricID(MemoryMetric.swapTotal), .memoryBytes, gaps: gaps),
            pressure: VitalsMapping.memoryPressure(pressure.series, availability: pressure.availability, at: now),
            installed: installed,
            topUsers: topUsers,
            topUsersTime: topUsersTime,
            now: now
        )
    }

    // MARK: - Reading

    /// How far back the value now reads: the minute and the source's slowest interval and its slack before it.
    private var recentStart: Date {
        let slowest = capabilities[tails.kind.source].map(SourceReader.slowest) ?? 0
        return now.addingTimeInterval(-(60 + slowest + VitalSeries.holdSlack + 1))
    }

    private func reader() -> SourceReader {
        SourceReader(
            provider: provider,
            id: tails.kind.source,
            capabilities: capabilities[tails.kind.source],
            isWatched: watch.isWatched,
            watchedSince: watch.since,
            since: recentStart
        )
    }

    /// The source's gaps of the hour, and the minute before it the lines keep, that started by now.
    private func hourGaps(of source: MetricSourceID) async -> [ObservationGap] {
        await provider.gaps(of: source, since: now.addingTimeInterval(-DropdownTails.kept)).filter { $0.from <= now }
    }

    /// The gaps of the hour that reach into the recent readings.
    private func recentGaps(_ gaps: [ObservationGap]) -> [ObservationGap] {
        let start = recentStart
        return gaps.filter { $0.to >= start }
    }

    /// A metric's recent points, none dated after now.
    private func recentPoints(_ metric: MetricID) async -> [MetricPoint] {
        await Array(provider.points(of: metric, since: recentStart).prefix { $0.time <= now })
    }

    /// A metric from its recent readings: what is shown now.
    private func recent(_ metric: MetricID, _ unit: VitalUnit, gaps: [ObservationGap]) async -> VitalMetric {
        await reader().metric(metric.name, unit, points: recentPoints(metric), gaps: recentGaps(gaps))
    }

    /// A chart's line: the tail's hour and the minute before it, none dated after now, with the source's gaps of them.
    private func line(_ metric: MetricID, _ unit: VitalUnit, gaps: [ObservationGap]) -> VitalMetric {
        let points = (tails.points[metric] ?? []).prefix { $0.time <= now }
        return reader().metric(metric.name, unit, points: Array(points), gaps: gaps)
    }

    /// A fact the CPU's facts hold, with their reason when they are not known.
    private static func fact<Fact>(_ facts: Observed<CPUFacts>, _ fact: KeyPath<CPUFacts, Observed<Fact>>)
        -> Observed<Fact>
    {
        switch facts {
        case let .known(value): value[keyPath: fact]
        case let .unknown(reason): .unknown(reason)
        }
    }
}
