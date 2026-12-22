// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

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

/// What a dropdown shows at one moment (A7a to A7e), read from the provider and the feed's tails
/// (docs/engineering/views.md §6.7).
///
/// - **The chart's lines** are the tails' hour, with the source's gaps of the hour.
/// - **What is shown now** (the header's value, the cores, the load averages, used memory, swap, the pressure, the
///   volumes' space, the battery's state and times) comes from the sampler's recent readings: a minute, and the
///   source's slowest interval and slack before it.
/// - **Each reading is judged** at the interval in force, or at the slower one for a reading taken before its source
///   was last set to be watched (`watches`, the attention board's times), so a value does not flash "No reading" as
///   the dropdown opens. A dropdown of two sources, the disk's, judges each by its own.
/// - **Facts** (the core count, the boot time, installed memory, the network's interfaces, the volumes) are unknown
///   until read.
/// - **Nothing dated after "now"** is used: every point and gap is cut at it, and a core whose only readings are after
///   it is not one yet.
/// - **The top users** are given, made by the feed from the latest pass (`DropdownProcessList`).
struct DropdownReadings {
    let provider: any VitalsProvider
    let now: Date
    let capabilities: [MetricSourceID: SourceCapabilities]

    /// Whether each of the dropdown's sources is watched, and since when.
    let watches: [MetricSourceID: MeterWatch]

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
        case .network: await .network(network())
        case .disk: await .disk(disk())
        case .battery: await .battery(battery())
        }
    }

    // MARK: - CPU

    /// The load averages' metrics, in the order the dropdown shows them.
    static let loadAverages = [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]

    func cpu() async -> CPUDropdown {
        let source = await source(CPUFacts.source)
        var loads: [VitalMetric] = []
        for name in Self.loadAverages {
            await loads.append(recent(MetricID(name), .load, from: source))
        }
        let facts = await provider.facts(CPUFacts.self)
        return await CPUDropdown(
            usage: recent(MetricID(CPUMetric.usage), .fraction, from: source),
            user: line(MetricID(CPUMetric.user), .fraction, from: source),
            system: line(MetricID(CPUMetric.system), .fraction, from: source),
            cores: cores(from: source),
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
    private func cores(from source: Source) async -> [VitalMetric] {
        let indices = await provider.metrics(of: CPUFacts.source).compactMap { metric -> Int? in
            guard metric.name == CPUMetric.coreUsage, case let .index(index)? = metric.instance, index >= 0 else {
                return nil
            }
            return index
        }
        var cores: [VitalMetric] = []
        for index in indices.sorted() {
            guard cores.count < CPUDetail.maximumCores else { break }
            let core = await recent(MetricID(CPUMetric.coreUsage, instance: .index(index)), .fraction, from: source)
            if core.series.points.isEmpty {
                let hour = await provider.points(
                    of: MetricID(CPUMetric.coreUsage, instance: .index(index)),
                    since: now.addingTimeInterval(-SystemTails.hour)
                )
                guard let first = hour.first, first.time <= now else { continue }
            }
            cores.append(core)
        }
        return cores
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

    // MARK: - Memory

    func memory() async -> MemoryDropdown {
        let source = await source(MemoryFacts.source)
        let pressure = await recent(MetricID(MemoryMetric.pressure), .fraction, from: source)
        let installed: Observed<Int64> = switch await provider.facts(MemoryFacts.self) {
        case let .known(facts): .known(facts.physicalMemory)
        case let .unknown(reason): .unknown(reason)
        }
        return await MemoryDropdown(
            usedShare: recent(MetricID(MemoryMetric.usedShare), .fraction, from: source),
            used: recent(MetricID(MemoryMetric.used), .memoryBytes, from: source),
            app: line(MetricID(MemoryMetric.app), .memoryBytes, from: source),
            wired: line(MetricID(MemoryMetric.wired), .memoryBytes, from: source),
            compressed: line(MetricID(MemoryMetric.compressed), .memoryBytes, from: source),
            swapUsed: recent(MetricID(MemoryMetric.swapUsed), .memoryBytes, from: source),
            swapTotal: recent(MetricID(MemoryMetric.swapTotal), .memoryBytes, from: source),
            pressure: VitalsMapping.memoryPressure(pressure.series, availability: pressure.availability, at: now),
            installed: installed,
            topUsers: topUsers,
            topUsersTime: topUsersTime,
            now: now
        )
    }
}

// MARK: - Reading

extension DropdownReadings {
    /// One of the dropdown's sources, as its metrics are read from it.
    struct Source {
        /// Reads from the start of the recent readings: the minute, and the source's slowest interval and its slack.
        let reader: SourceReader

        /// The source's gaps of the hour, and the minute before it the lines keep, that started by now.
        let gaps: [ObservationGap]
    }

    /// A source, with its gaps read.
    func source(_ id: MetricSourceID) async -> Source {
        let slowest = capabilities[id].map(SourceReader.slowest) ?? 0
        let watch = watches[id] ?? .background
        let gaps = await provider.gaps(of: id, since: now.addingTimeInterval(-DropdownTails.kept))
        return Source(
            reader: SourceReader(
                provider: provider,
                id: id,
                capabilities: capabilities[id],
                isWatched: watch.isWatched,
                watchedSince: watch.since,
                since: now.addingTimeInterval(-(60 + slowest + VitalSeries.holdSlack + 1))
            ),
            gaps: gaps.filter { $0.from <= now }
        )
    }

    /// A metric from its recent readings, none dated after now, with the gaps that reach into them: what is shown now.
    func recent(_ metric: MetricID, _ unit: VitalUnit, from source: Source) async -> VitalMetric {
        let points = await source.reader.points(metric).prefix { $0.time <= now }
        let gaps = source.gaps.filter { $0.to >= source.reader.since }
        return source.reader.metric(metric.name, unit, points: Array(points), gaps: gaps)
    }

    /// A chart's line: the tail's hour and the minute before it, none dated after now, with the source's gaps of them.
    func line(_ metric: MetricID, _ unit: VitalUnit, from source: Source) -> VitalMetric {
        let points = (tails.points[metric] ?? []).prefix { $0.time <= now }
        return source.reader.metric(metric.name, unit, points: Array(points), gaps: source.gaps)
    }
}
