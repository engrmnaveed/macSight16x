// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The demo vitals against the copy guide's two lines of sample vitals (`docs/design/copy-guide.md` §8).
///
/// Each line is rebuilt from what the provider serves at "now", through `SightFormatter`, and compared with the guide
/// character for character. The parts demo mode leaves out, because the live product cannot show them yet, are
/// written here as the guide has them, and the tests below check that the provider has nothing to show for each.
struct DemoVitalsCopyGuideTests {
    static let format = Day.formatter

    /// The parts of the first line that demo mode does not serve.
    enum LeftOut {
        /// Usage by kind of core: no documented interface says which core is of which kind.
        static let coreKinds = " (performance cores 31%, efficiency cores 9%)"
        /// The Wi-Fi network's name: it needs Location permission, and no source reads it.
        static let wifiName = " \"Studio-5G\""
    }

    @Test func `the vitals line is what demo serves, with what live cannot show left out`() async throws {
        let line = try CopyGuide.line(after: "**Vitals:**")
        let served = try await "CPU \(Self.percent(CPUMetric.usage))" + LeftOut.coreKinds
            + ", load \(Self.twoDecimals(Hour.value(CPUMetric.loadOneMinute)))"
            + " · \(Self.memoryPart())"
            + " · \(Self.networkPart())" + LeftOut.wifiName
            + " · \(Self.diskPart())"
            + " · \(Self.batteryPart())"
            + " · \(Self.temperaturePart())"
            + " · \(Self.fanPart())"
            + " · \(Self.partPowerPart())"
            + " · GPU \(Self.percent(GPUMetric.usage))."
        #expect(served == line)
    }

    @Test func `the detailed vitals line is what demo mode serves`() async throws {
        let line = try CopyGuide.line(after: "**Vitals in detail:**")
        let served = try await [
            Self.cpuDetail(),
            Self.memoryDetail(),
            "Network private address \(Self.wifi().ipv4Addresses.map(\.text).joined(separator: ", "))",
            "Disk read \(Self.rate(DiskIOMetrics.readRate)), write \(Self.rate(DiskIOMetrics.writeRate))",
            Self.volumesDetail(),
        ].joined(separator: " · ") + "."
        #expect(served == line)
    }

    // MARK: - What is left out has nothing to come from

    @Test func `usage by kind of core is not served, as live gives none on Apple silicon`() async throws {
        let cpu = try #require(await Hour.atNow.capabilities(of: "cpu"))
        for name in [CPUMetric.levelUsage, CPUMetric.levelUser, CPUMetric.levelSystem] {
            #expect(cpu.coverage(of: name) == .unavailable)
        }
        let names = await Set(Hour.atNow.metrics(of: "cpu").map(\.name))
        #expect(names == [
            CPUMetric.usage, CPUMetric.user, CPUMetric.system,
            CPUMetric.coreUsage, CPUMetric.coreUser, CPUMetric.coreSystem,
            CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes,
        ])
    }

    @Test func `no fact holds a Wi-Fi network's name`() async throws {
        let interface = try await Self.wifi()
        let fields = Set(Mirror(reflecting: interface).children.compactMap(\.label))
        #expect(fields == ["name", "kind", "isUp", "ipv4Addresses", "ipv6Addresses"])
    }

    @Test func `no metric gives the battery's condition, and its other figures are the frame's`() async throws {
        let battery = try #require(await Hour.atNow.capabilities(of: "battery"))
        #expect(battery.coverage(of: BatteryMetric.health) == .unavailable)
        // "Health 91%" and "Cycles 212" in the battery dropdown's frame (A7e).
        #expect(try await Self.percent(BatteryMetric.maximumCapacity) == "91%")
        #expect(try await Hour.value(BatteryMetric.cycles) == 212)
    }

    /// The frames draw the processor's, the GPU's and the enclosure's temperature, and a left and a right fan. No
    /// source can name any of them (docs/engineering/vitals/README.md), so nothing here has such a name.
    @Test func `no figure is of a part that no source can name`() async {
        let temperatures = await Set(Hour.atNow.metrics(of: TemperatureMetric.source))
        #expect(temperatures == Set([
            TemperatureMetric.hottest, TemperatureMetric.sensorsHottest, TemperatureMetric.sensorsAverage,
            TemperatureMetric.ssd, TemperatureMetric.battery,
        ].map { MetricID($0) }))
        let fans = await Set(Hour.atNow.metrics(of: FanMetric.source))
        #expect(fans == [
            MetricID(FanMetric.speed, instance: .index(0)), MetricID(FanMetric.speed, instance: .index(1)),
        ])
    }

    // MARK: - The parts, rebuilt

    static func memoryPart() async throws -> String {
        let memory = try await Hour.facts(MemoryFacts.self)
        let pressure = try await #require(MemoryPressure(rawValue: Int(Hour.value(MemoryMetric.pressure))))
        let swap = try await Hour.value(MemoryMetric.swapUsed)
        let swapText = swap == 0 ? "no swap" : "\(format.memorySize(Int64(swap))) swap"
        return try await "Memory \(Self.percent(MemoryMetric.usedShare)) of \(format.memorySize(memory.physicalMemory))"
            + ", pressure \(Self.word(for: pressure)), \(swapText)"
    }

    static func networkPart() async throws -> String {
        let received = try await Self.rate(NetworkMetrics.receivedRate)
        let sent = try await Self.rate(NetworkMetrics.sentRate)
        let kind = try #require(try await Self.wifi().kind.knownValue)
        return "Network ↓ \(received) ↑ \(sent) on \(Self.word(for: kind))"
    }

    static func diskPart() async throws -> String {
        let volumes = try await Hour.facts(DiskSpaceFacts.self).volumes
        let startup = try #require(volumes.first { $0.isStartup == .known(true) })
        return try await "Disk \(Self.space(of: startup))"
    }

    static func batteryPart() async throws -> String {
        let state = try await #require(BatteryState(rawValue: Int(Hour.value(BatteryMetric.state))))
        #expect(state == .onBattery)
        let left = try await Hour.value(BatteryMetric.timeToEmpty)
        return try await "Battery \(Self.percent(BatteryMetric.charge)), \(format.duration(.seconds(left))) left"
            + ", drawing \(format.watts(Hour.value(PowerMetric.draw)))"
    }

    static func temperaturePart() async throws -> String {
        let written = try await [TemperatureMetric.hottest, TemperatureMetric.ssd, TemperatureMetric.battery]
            .asyncMap { try await format.temperature(celsius: Hour.value($0)) }
        return "Hottest sensor \(written[0]) (SSD \(written[1]), battery \(written[2]))"
    }

    static func fanPart() async throws -> String {
        let fans = try await Hour.facts(FanFacts.self).fans
        let speeds = try await fans.asyncMap { try await Hour.value(FanMetric.speed, .index($0.index)) }
        let fastest = try #require(speeds.max())
        let each = zip(fans, speeds).map { "Fan \($0.index + 1) \(format.fanSpeed(revolutionsPerMinute: $1))" }
        return "Fans \(format.fanSpeed(revolutionsPerMinute: fastest)) (\(each.joined(separator: ", ")))"
    }

    static func partPowerPart() async throws -> String {
        let written = try await [ComponentPowerMetric.cpu, ComponentPowerMetric.memory, ComponentPowerMetric.neural]
            .asyncMap { try await format.watts(Hour.value($0)) }
        return "Processor \(written[0]), memory \(written[1]), Neural Engine \(written[2])"
    }

    static func cpuDetail() async throws -> String {
        let cpu = try await Hour.facts(CPUFacts.self)
        let cores = try #require(cpu.physicalCores.knownValue)
        let boot = try #require(cpu.bootTime.knownValue)
        let loads = try await [CPUMetric.loadOneMinute, CPUMetric.loadFiveMinutes, CPUMetric.loadFifteenMinutes]
            .asyncMap { try await Self.twoDecimals(Hour.value($0)) }
        return try await "CPU \(cores) cores, user \(Self.percent(CPUMetric.user))"
            + ", system \(Self.percent(CPUMetric.system))"
            + ", load averages \(loads[0]), \(loads[1]) and \(loads[2])"
            + ", uptime \(format.duration(.seconds(Day.now.timeIntervalSince(boot))))"
    }

    static func memoryDetail() async throws -> String {
        let parts = try await [MemoryMetric.used, MemoryMetric.app, MemoryMetric.wired, MemoryMetric.compressed]
            .asyncMap { try await format.memorySize(Int64(Hour.value($0))) }
        return "Memory \(parts[0]) used: app \(parts[1]), wired \(parts[2]), compressed \(parts[3])"
    }

    static func volumesDetail() async throws -> String {
        let volumes = try await Hour.facts(DiskSpaceFacts.self).volumes
        let described = try await volumes.asyncMap { volume in
            let name = try #require(volume.name.knownValue).untrusted
            let place = volume.isInternal == .known(true) ? "" : "external, "
            return try await "\(name), \(place)\(Self.space(of: volume))"
        }
        return "Volumes " + described.joined(separator: "; ")
    }

    // MARK: - Words and numbers

    static func percent(_ name: MetricName) async throws -> String {
        try await format.percent(fraction: Hour.value(name))
    }

    static func rate(_ name: MetricName) async throws -> String {
        try await format.byteRate(bytesPerSecond: Hour.value(name))
    }

    static func space(of volume: DiskVolume) async throws -> String {
        let free = try await Hour.value(DiskSpaceMetrics.available, volume.instance)
        let total = try await Hour.value(DiskSpaceMetrics.total, volume.instance)
        return "\(format.byteSize(Int64(free))) free of \(format.byteSize(Int64(total)))"
    }

    /// A load average with two decimals. M1-12 is adding a formatter for it to `SightCore`; until then the test
    /// writes it itself.
    static func twoDecimals(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_GB")))
    }

    /// The guide's word for a pressure state. The dropdown (M1-12) owns the words a screen shows.
    static func word(for pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }

    static func word(for kind: NetworkInterfaceKind) -> String {
        switch kind {
        case .wifi: "Wi-Fi"
        case .wired: "Ethernet"
        case .cellular: "cellular"
        case .other: "another interface"
        }
    }

    /// The one interface that carries the Mac's traffic: up, and counted in the totals.
    static func wifi() async throws -> NetworkInterfaceFacts {
        let carriers = try await Hour.facts(NetworkFacts.self).interfaces.filter { interface in
            interface.isUp && interface.kind.knownValue?.countsTowardTotals == true
        }
        try #require(carriers.count == 1, "Expected one interface that carries traffic, found \(carriers.count)")
        return carriers[0]
    }
}
