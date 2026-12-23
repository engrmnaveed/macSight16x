// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// The six sources System's overview reads, with what each covers, on the live rules; the CPU's covers what the CPU
/// detail reads too.
enum SystemTable {
    static let cpu = SourceCapabilities(coverage: [
        CPUMetric.usage: .exact, CPUMetric.user: .exact, CPUMetric.system: .exact, CPUMetric.coreUsage: .exact,
        CPUMetric.loadOneMinute: .exact, CPUMetric.loadFiveMinutes: .exact, CPUMetric.loadFifteenMinutes: .exact,
    ])
    static let memory = SourceCapabilities(coverage: [MemoryMetric.usedShare: .exact, MemoryMetric.pressure: .exact])
    static let network = SourceCapabilities(coverage: [
        NetworkMetrics.receivedRate: .exact, NetworkMetrics.sentRate: .exact, NetworkMetrics.connectivity: .exact,
    ])
    static let diskIO = SourceCapabilities(coverage: [DiskIOMetrics.readRate: .exact, DiskIOMetrics.writeRate: .exact])
    static let battery = SourceCapabilities(
        coverage: [
            BatteryMetric.charge: .exact, BatteryMetric.state: .exact,
            BatteryMetric.timeToEmpty: .exact, BatteryMetric.timeToFull: .exact,
        ],
        rule: SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60))
    )

    /// A laptop: all six.
    static let laptop: [MetricSourceID: SourceCapabilities] = [
        CPUFacts.source: cpu,
        MemoryFacts.source: memory,
        NetworkMetrics.source: network,
        DiskIOMetrics.source: diskIO,
        DiskSpaceMetrics.source: GlanceTable.disk,
        BatteryMetric.source: battery,
    ]

    /// Booted 6 days 4 hours before the history tests' base, as the copy guide's Mac was.
    static let bootTime = History.base.addingTimeInterval(-(6 * 86400 + 4 * 3600))

    static let cores = CPUFacts(
        physicalCores: .known(12),
        logicalCores: .known(12),
        levels: .unknown(.notReported),
        bootTime: .known(bootTime)
    )
    static let installed: Int64 = 24 * 1_073_741_824
}

/// What each source reads at a time, for a world's samples: the copy guide's sample values unless a test says
/// otherwise. `nil` is a reading that gave nothing.
struct SystemValues: Sendable {
    /// Twelve cores whose mean is the copy guide's 23%, from 6% to 44% (A7a).
    static let coreShares: [Double?] = [0.06, 0.08, 0.10, 0.12, 0.30, 0.28, 0.26, 0.24, 0.22, 0.25, 0.44, 0.41]

    var usage: @Sendable (Date) -> Double? = { _ in 0.23 }
    var user: @Sendable (Date) -> Double? = { _ in 0.17 }
    var system: @Sendable (Date) -> Double? = { _ in 0.06 }
    var cores: @Sendable (Date) -> [Double?] = { _ in SystemValues.coreShares }
    var load: @Sendable (Date) -> Double? = { _ in 2.41 }
    var loadFive: @Sendable (Date) -> Double? = { _ in 2.18 }
    var loadFifteen: @Sendable (Date) -> Double? = { _ in 1.96 }
    var share: @Sendable (Date) -> Double? = { _ in 0.61 }
    var received: @Sendable (Date) -> Double? = { _ in 4_200_000 }
    var sent: @Sendable (Date) -> Double? = { _ in 310_000 }
    var connectivity: @Sendable (Date) -> Double? = { _ in Double(NetworkConnectivity.connected.rawValue) }
    var read: @Sendable (Date) -> Double? = { _ in 18_000_000 }
    var write: @Sendable (Date) -> Double? = { _ in 6_000_000 }
    var charge: @Sendable (Date) -> Double? = { _ in 0.78 }
    var batteryState: @Sendable (Date) -> Double? = { _ in Double(BatteryState.onBattery.rawValue) }
    var timeLeft: @Sendable (Date) -> Double? = { _ in 18720 }
}

/// Samples of System's six sources, as the sampler dates them: when each read began.
enum SystemSample {
    static func reading(_ value: Double?) -> Observed<Double> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }

    /// The CPU's readings at a time: usage, user and system time, each core's usage and the three load averages.
    static func cpu(at time: Date, _ values: SystemValues) -> MetricSample {
        var readings: [MetricID: Observed<Double>] = [
            MetricID(CPUMetric.usage): reading(values.usage(time)),
            MetricID(CPUMetric.user): reading(values.user(time)),
            MetricID(CPUMetric.system): reading(values.system(time)),
            MetricID(CPUMetric.loadOneMinute): reading(values.load(time)),
            MetricID(CPUMetric.loadFiveMinutes): reading(values.loadFive(time)),
            MetricID(CPUMetric.loadFifteenMinutes): reading(values.loadFifteen(time)),
        ]
        for (core, share) in values.cores(time).enumerated() {
            readings[MetricID(CPUMetric.coreUsage, instance: .index(core))] = reading(share)
        }
        return MetricSample(source: CPUFacts.source, time: time, readings: readings)
    }

    /// The four sources read every second while watched, at one wakeup.
    static func wakeup(at time: Date, _ values: SystemValues) -> [MetricSample] {
        [
            cpu(at: time, values),
            MetricSample(source: MemoryFacts.source, time: time.addingTimeInterval(0.000_02), readings: [
                MetricID(MemoryMetric.usedShare): reading(values.share(time)),
                MetricID(MemoryMetric.pressure): reading(Double(MemoryPressure.normal.rawValue)),
            ]),
            MetricSample(source: NetworkMetrics.source, time: time.addingTimeInterval(0.000_04), readings: [
                MetricID(NetworkMetrics.receivedRate): reading(values.received(time)),
                MetricID(NetworkMetrics.sentRate): reading(values.sent(time)),
                MetricID(NetworkMetrics.connectivity): reading(values.connectivity(time)),
            ]),
            MetricSample(source: DiskIOMetrics.source, time: time.addingTimeInterval(0.000_06), readings: [
                MetricID(DiskIOMetrics.readRate): reading(values.read(time)),
                MetricID(DiskIOMetrics.writeRate): reading(values.write(time)),
            ]),
        ]
    }

    static func battery(at time: Date, _ values: SystemValues) -> MetricSample {
        MetricSample(source: BatteryMetric.source, time: time, readings: [
            MetricID(BatteryMetric.charge): reading(values.charge(time)),
            MetricID(BatteryMetric.state): reading(values.batteryState(time)),
            MetricID(BatteryMetric.timeToEmpty): reading(values.timeLeft(time)),
        ])
    }

    static func disk(at time: Date) -> MetricSample {
        GlanceTable.diskSample(at: time, available: 412_000_000_000, total: 994_000_000_000)
    }
}

/// A System feed over a scripted provider, a history handle, an optional store and per-process provider, and an
/// attention board, on a clock the test moves. "Now" starts at 10:00:00.5 on the history tests' day.
@MainActor
struct SystemWorld {
    nonisolated static let start = History.base.addingTimeInterval(0.5)

    let provider: ScriptedProvider
    let clock: TestNow
    let history: VitalsHistoryHandle
    let processes: ScriptedProcesses?
    let board: AttentionBoard
    let feed: SystemFeed

    /// What the sources read. Changed, the hour is no longer the one recorded once for every world.
    var values: SystemValues {
        didSet { readsTheSampleValues = false }
    }

    /// Whether `values` are still the copy guide's sample values the world was made with.
    private(set) var readsTheSampleValues: Bool

    /// Sources that stopped being read, with no gap recorded, after a second from the start.
    var stopped: [MetricSourceID: TimeInterval] = [:]

    /// The whole hour up to now at the copy guide's sample values, every source read: what most tests record, made once
    /// for every world. A provider that takes it holds what recording each of its samples in order would give.
    nonisolated static let sampleHour: ScriptedRecording = {
        var recording = ScriptedRecording()
        for second in stride(from: -3599.0, through: 0, by: 1) {
            for sample in samples(at: second, values: SystemValues(), stopped: [:]) {
                recording.record(sample, keepingTimeOrder: false)
            }
        }
        return recording
    }()

    /// Makes a world with the laptop's six sources in the provider's list, its facts read, and history as given, whose
    /// sources read `values`, or the copy guide's sample values when there are none. A provider that keeps time order
    /// records as the sampler's ring does, so setting the clock back drops what it held from the time that repeats.
    /// `listing`, when given, is how the feed learns the list of sources, so a test can hold it.
    static func make(
        table: [MetricSourceID: SourceCapabilities] = SystemTable.laptop,
        sources: Set<MetricSourceID>? = nil,
        listing: (@MainActor () async -> Set<MetricSourceID>)? = nil,
        history: VitalsHistoryHandle.State = .closed,
        processes: Bool = true,
        values: SystemValues? = nil,
        range: SystemRange = .hour,
        keepsTimeOrder: Bool = false
    ) async -> SystemWorld {
        let provider = ScriptedProvider(table: table, keepsTimeOrder: keepsTimeOrder)
        await provider.set(facts: SystemTable.cores)
        await provider.set(facts: MemoryFacts(physicalMemory: SystemTable.installed))
        await provider.set(facts: GlanceTable.volumes)
        let clock = TestNow(start)
        let handle = VitalsHistoryHandle(history)
        let perProcess = processes ? ScriptedProcesses() : nil
        let board = AttentionBoard(provider: provider, processes: perProcess, now: clock.closure)
        let list = sources ?? Set(table.keys)
        let feed = SystemFeed(
            provider: provider,
            now: clock.closure,
            sources: listing ?? { list },
            history: handle,
            processes: perProcess,
            board: board,
            range: range
        )
        return SystemWorld(
            provider: provider,
            clock: clock,
            history: handle,
            processes: perProcess,
            board: board,
            feed: feed,
            values: values ?? SystemValues(),
            readsTheSampleValues: values == nil
        )
    }

    /// Records the sampler's readings from `from` to `through` seconds before now, every second for the four sources
    /// read so while watched, every five for the battery and every ten for disk space, as if someone had watched them.
    /// The whole hour at the sample values, into a provider that holds nothing yet, is `sampleHour`, made once.
    func record(from: TimeInterval, through: TimeInterval = 0) async {
        if readsTheSampleValues, stopped.isEmpty, from == -3599, through == 0, await provider.adopt(Self.sampleHour) {
            return
        }
        var all: [MetricSample] = []
        for second in stride(from: from, through: through, by: 1) {
            all += samples(at: second)
        }
        // One call to the provider for the whole stretch: a call per sample made the hour 16,000 hops to and from the
        // main actor, which every test of the package shares.
        await provider.record(all)
    }

    /// What the sources read at a second from the start: the four read every second, the battery every five and disk
    /// space every ten, less the sources that have stopped.
    func samples(at second: TimeInterval) -> [MetricSample] {
        Self.samples(at: second, values: values, stopped: stopped)
    }

    nonisolated static func samples(
        at second: TimeInterval,
        values: SystemValues,
        stopped: [MetricSourceID: TimeInterval]
    ) -> [MetricSample] {
        let time = start.addingTimeInterval(second - 0.5)
        var samples = SystemSample.wakeup(at: time, values)
        if Int(second).isMultiple(of: 5) {
            samples.append(SystemSample.battery(at: time, values))
        }
        if Int(second).isMultiple(of: 10) {
            samples.append(SystemSample.disk(at: time))
        }
        // A source that stopped reads nothing after its second.
        return samples.filter { stopped[$0.source].map { second <= $0 } ?? true }
    }

    /// Shows a page and waits for its first overview, or, with a store whose reads a test holds, until the feed has
    /// done all it can without the store's answer.
    func show(_ page: SystemRoute = .overview, awaitingHistory: Bool = true) async {
        feed.setPage(page)
        await feed.settle(awaitingHistory: awaitingHistory)
        await board.settle()
    }

    /// One wakeup `seconds` after the start: the four sources read every second (and the battery and disk space on
    /// their own seconds) are recorded, the clock moves just past them, and the feed takes the updates.
    func wakeup(at seconds: TimeInterval, awaitingHistory: Bool = true) async {
        let updates = await provider.record(samples(at: seconds))
        clock.set(Self.start.addingTimeInterval(seconds))
        for update in updates {
            feed.take(update)
        }
        await feed.settle(awaitingHistory: awaitingHistory)
    }

    /// Does something, then waits until the feed has published an overview other than the one it showed, and is idle
    /// again: for what reaches the feed in a task of its own, such as a pass of the per-process sampler.
    func published(after action: () async -> Void) async {
        let (changed, change) = AsyncStream<Void>.makeStream()
        withObservationTracking {
            _ = feed.overview
            _ = feed.cpuDetail
        } onChange: {
            change.yield()
        }
        await action()
        for await _ in changed {
            break
        }
        await feed.settle()
    }

    /// A pass of the per-process sampler: publishes it and waits for the overview it gives.
    func pass(_ snapshot: ProcessSnapshot) async {
        await published { await processes?.publish(snapshot) }
    }

    /// The overview now, which every test of a state reads.
    var overview: SystemOverview? {
        feed.overview
    }

    /// The CPU detail now, which every test of its states reads.
    var detail: CPUDetail? {
        feed.cpuDetail
    }
}

/// Per-process snapshots for the lists' tests.
enum SystemSnapshots {
    static func key(_ pid: Int32) -> ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_796_000_000_000_000 + Int64(pid))
    }

    static func app(_ name: String) -> AppBundle {
        AppBundle(path: ObservedString("/Applications/\(name).app"), name: ObservedString(name))
    }

    static func process(
        _ pid: Int32,
        _ name: String,
        app: AppBundle?,
        cpu: Observed<Double>,
        memory: Double = 100_000_000,
        disk: Double = 1000,
        energy: Observed<Double> = .known(0.5)
    ) -> ProcessUsage {
        ProcessUsage(
            key: key(pid),
            name: .known(ObservedString(name)),
            path: .known(ObservedString(app
                    .map { "\($0.path.untrusted)/Contents/MacOS/\(name)" } ?? "/usr/bin/\(name)")),
            app: app,
            cpu: cpu,
            memory: .known(memory),
            diskRead: .known(disk),
            diskWrite: .known(disk),
            energy: energy
        )
    }

    /// A group of processes, their figures added up as the sampler adds them; unknown when any member's is.
    static func group(_ members: [ProcessUsage]) -> ProcessGroup {
        func sum(_ figure: (ProcessUsage) -> Observed<Double>) -> Observed<Double> {
            var total = 0.0
            for member in members {
                guard case let .known(value) = figure(member) else { return .unknown(.notReported) }
                total += value
            }
            return .known(total)
        }
        let app = members.first?.app
        return ProcessGroup(
            id: app.map { .app($0.path) } ?? .process(members[0].key),
            app: app,
            processes: members.map(\.key),
            cpu: sum(\.cpu),
            memory: sum(\.memory),
            diskRead: sum(\.diskRead),
            diskWrite: sum(\.diskWrite),
            energy: sum(\.energy)
        )
    }

    /// A pass that read every process given, grouped as given, with some processes it could not read.
    static func snapshot(
        _ groups: [[ProcessUsage]],
        notReadable: Int = 214,
        at time: Date = History.base
    ) -> ProcessSnapshot {
        let processes = groups.flatMap(\.self).sorted { ($0.key.pid, $0.key.startMicroseconds) < (
            $1.key.pid,
            $1.key.startMicroseconds
        ) }
        return ProcessSnapshot(
            time: time,
            scope: .sameUser,
            coverage: ProcessCoverage(read: processes.count, notReadable: notReadable, exited: 0),
            processes: processes,
            groups: groups.map(group),
            unattributedCPU: .unknown(.notReported)
        )
    }

    /// The copy guide's apps: Claude Code, Xcode with six processes, Cursor, Slack and Safari, and a lone `git`.
    static var calm: ProcessSnapshot {
        calmPass(at: History.base)
    }

    /// The copy guide's apps in a pass that began at a time.
    static func calmPass(at time: Date) -> ProcessSnapshot {
        let claude = app("Claude Code")
        let xcode = app("Xcode")
        return snapshot([
            [
                process(47102, "node", app: claude, cpu: .known(0.73), memory: 820_000_000, energy: .known(1.6)),
                process(47388, "node", app: claude, cpu: .known(0.35), memory: 310_000_000, energy: .known(0.8)),
            ],
            (0 ..< 6).map { index in
                process(700 + Int32(index), "Xcode \(index)", app: xcode, cpu: .known(0.1 * Double(index)))
            },
            [process(900, "Cursor", app: app("Cursor"), cpu: .known(0.48), memory: 1_200_000_000)],
            [process(910, "Slack", app: app("Slack"), cpu: .known(0.12))],
            [process(920, "Safari", app: app("Safari"), cpu: .known(0.06), disk: 3_000_000)],
            [process(47240, "git", app: nil, cpu: .known(0.084))],
        ], at: time)
    }
}
