// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The ten sources System's overview reads, with what each covers, on the live rules; the CPU's covers what the CPU
/// detail reads too, and the parts' power is read from 4× only.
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
    static let temperature = SourceCapabilities(
        coverage: [
            TemperatureMetric.hottest: .exact, TemperatureMetric.sensorsHottest: .exact,
            TemperatureMetric.sensorsAverage: .exact, TemperatureMetric.battery: .exact, TemperatureMetric.ssd: .exact,
        ],
        rule: SamplingRule(whileWatched: .seconds(2), otherwise: nil)
    )
    static let fans = SourceCapabilities(coverage: [FanMetric.speed: .exact])
    static let gpu = SourceCapabilities(coverage: [GPUMetric.usage: .exact, GPUMetric.memoryUsed: .exact])
    static let partPower = SourceCapabilities(
        coverage: [
            ComponentPowerMetric.cpu: .exact, ComponentPowerMetric.memory: .exact, ComponentPowerMetric.neural: .exact,
        ],
        rule: SamplingRule(whileWatched: .seconds(5), otherwise: nil)
    )

    /// A laptop with fans: all ten.
    static let laptop: [MetricSourceID: SourceCapabilities] = [
        CPUFacts.source: cpu,
        MemoryFacts.source: memory,
        NetworkMetrics.source: network,
        DiskIOMetrics.source: diskIO,
        DiskSpaceMetrics.source: GlanceTable.disk,
        BatteryMetric.source: battery,
        TemperatureMetric.source: temperature,
        FanMetric.source: fans,
        GPUMetric.source: gpu,
        ComponentPowerMetric.source: partPower,
    ]

    /// Two fans, whose limits the Mac does not give.
    static let twoFans = FanFacts(fans: [0, 1].map { index in
        FanFacts.Fan(index: index, minimum: .unknown(.notReported), maximum: .unknown(.notReported))
    })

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
    var hottest: @Sendable (Date) -> Double? = { _ in 58 }
    var ssdHeat: @Sendable (Date) -> Double? = { _ in 41 }
    var batteryHeat: @Sendable (Date) -> Double? = { _ in 33 }
    var otherHeat: @Sendable (Date) -> Double? = { _ in 58 }
    var fanSpeeds: @Sendable (Date) -> [Double?] = { _ in [2350, 2330] }
    var gpu: @Sendable (Date) -> Double? = { _ in 0.12 }
    var processorPower: @Sendable (Date) -> Double? = { _ in 6.1 }
    var memoryPower: @Sendable (Date) -> Double? = { _ in 1.2 }
    var neuralPower: @Sendable (Date) -> Double? = { _ in 0 }
}

/// Samples of System's ten sources, as the sampler dates them: when each read began.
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

    /// The fans and the GPU, read every second while watched, at one wakeup.
    static func undocumented(at time: Date, _ values: SystemValues) -> [MetricSample] {
        var speeds: [MetricID: Observed<Double>] = [:]
        for (fan, speed) in values.fanSpeeds(time).enumerated() {
            speeds[MetricID(FanMetric.speed, instance: .index(fan))] = reading(speed)
        }
        return [
            MetricSample(source: FanMetric.source, time: time.addingTimeInterval(0.000_08), readings: speeds),
            MetricSample(source: GPUMetric.source, time: time.addingTimeInterval(0.000_1), readings: [
                MetricID(GPUMetric.usage): reading(values.gpu(time)),
            ]),
        ]
    }

    static func temperature(at time: Date, _ values: SystemValues) -> MetricSample {
        MetricSample(source: TemperatureMetric.source, time: time, readings: [
            MetricID(TemperatureMetric.hottest): reading(values.hottest(time)),
            MetricID(TemperatureMetric.ssd): reading(values.ssdHeat(time)),
            MetricID(TemperatureMetric.battery): reading(values.batteryHeat(time)),
            MetricID(TemperatureMetric.sensorsHottest): reading(values.otherHeat(time)),
        ])
    }

    static func partPower(at time: Date, _ values: SystemValues) -> MetricSample {
        MetricSample(source: ComponentPowerMetric.source, time: time, readings: [
            MetricID(ComponentPowerMetric.cpu): reading(values.processorPower(time)),
            MetricID(ComponentPowerMetric.memory): reading(values.memoryPower(time)),
            MetricID(ComponentPowerMetric.neural): reading(values.neuralPower(time)),
        ])
    }

    /// The four sources a wakeup waits for, read every second while watched, at one wakeup.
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

    /// The deadline of the feed's reads of the store, which passes only when a test says so.
    let deadline: FixtureDeadline

    /// What the sources read. Changed, the hour is no longer the one recorded once for every world.
    var values: SystemValues {
        didSet { readsTheSampleValues = false }
    }

    /// Whether `values` are still the copy guide's sample values the world was made with.
    private(set) var readsTheSampleValues: Bool

    /// Sources that stopped being read, with no gap recorded, after a second from the start.
    var stopped: [MetricSourceID: TimeInterval] = [:]

    /// When the four sources macOS does not document are read at a wakeup, by what is watched.
    let sensors = SensorReads()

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

    /// Makes a world with the laptop's ten sources in the provider's list, its facts read, and history as given, whose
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
        await provider.set(facts: SystemTable.twoFans)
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
        let deadline = FixtureDeadline()
        feed.charts.reader.wait = { await deadline.wait($0) }
        return SystemWorld(
            provider: provider,
            clock: clock,
            history: handle,
            processes: perProcess,
            board: board,
            feed: feed,
            deadline: deadline,
            values: values ?? SystemValues(),
            readsTheSampleValues: values == nil
        )
    }

    /// Records the sampler's readings from `from` to `through` seconds before now, each source as often as it is read
    /// while watched, as if someone had watched them at 1×. The whole hour at the sample values, into a provider that
    /// holds nothing yet, is `sampleHour`, made once.
    func record(from: TimeInterval, through: TimeInterval = 0) async {
        let isSampleHour = readsTheSampleValues && stopped.isEmpty && from == -3599 && through == 0
        if isSampleHour, await provider.adopt(Self.sampleHour) {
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

    /// What the sources read at a second from the start while the overview is watched at 1×: six of them every second,
    /// the temperatures every two, the battery every five, and disk space every ten, less the sources that have
    /// stopped.
    func samples(at second: TimeInterval) -> [MetricSample] {
        Self.samples(at: second, values: values, stopped: stopped)
    }

    nonisolated static func samples(
        at second: TimeInterval,
        values: SystemValues,
        stopped: [MetricSourceID: TimeInterval]
    ) -> [MetricSample] {
        let time = start.addingTimeInterval(second - 0.5)
        var samples = SystemSample.wakeup(at: time, values) + SystemSample.undocumented(at: time, values)
        if Int(second).isMultiple(of: 2) {
            samples.append(SystemSample.temperature(at: time, values))
        }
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

    /// One wakeup `seconds` after the start: what the sources read at that second is recorded, the clock moves just
    /// past it, and the feed takes the updates. The four sources macOS does not document are read as what is watched
    /// has it (`SensorReads`), and the others as `samples(at:)` says.
    func wakeup(at seconds: TimeInterval, awaitingHistory: Bool = true) async {
        let sensors = await sensors.samples(
            at: Int(seconds),
            watched: provider.attentions.last?.watched ?? [],
            time: Self.start.addingTimeInterval(seconds - 0.5),
            values: values
        ).filter { stopped[$0.source].map { seconds <= $0 } ?? true }
        let others = samples(at: seconds).filter { !SensorReads.sources.contains($0.source) }
        let updates = await provider.record(others + sensors)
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

/// A failed check that names a world says only that: describing all it holds, an hour of readings, takes most of a
/// minute on the main actor, which every other test waits for.
extension SystemWorld: CustomTestStringConvertible, CustomTestReflectable {
    nonisolated var testDescription: String {
        "a world"
    }

    nonisolated var customTestMirror: Mirror {
        Mirror(self, children: [Mirror.Child]())
    }
}
