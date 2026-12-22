// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The demo hour holds together as the live sources' readings do: every reading within its source's table, read on
/// the source's grid, and the figures that depend on each other in agreement at every point.
struct DemoVitalsFixtureTests {
    static let gibibyte = 1_073_741_824.0
    static let page = 16384.0
    static let en0 = MetricInstance.named(ObservedString("en0"))
    static let lo0 = MetricInstance.named(ObservedString("lo0"))

    // MARK: - Tables and grid

    @Test func `every reading agrees with its source's table, and every covered metric is read`() async throws {
        let capabilities = await Hour.atNow.capabilities()
        for source in Hour.intervals.keys {
            let table = try #require(capabilities[source])
            #expect(table.isAvailable)
            let metrics = await Hour.atNow.metrics(of: source)
            // A UPS's charge is read only for a UPS, and this Mac has none.
            let covered = Set(table.coverage.keys).subtracting([PowerMetric.upsCharge])
            #expect(Set(metrics.map(\.name)) == covered)
            var contradictions = 0
            for metric in metrics {
                for point in await Hour.atNow.points(of: metric, since: .distantPast)
                    where !table.contradictions(in: [metric: point.value]).isEmpty
                {
                    contradictions += 1
                }
            }
            #expect(contradictions == 0, "\(source.text) has readings its table does not allow")
        }
    }

    @Test func `each source is read at its rule's interval while watched, as if watched all hour`() async {
        let capabilities = await Hour.atNow.capabilities()
        for (source, interval) in Hour.intervals {
            #expect(capabilities[source]?.rule.whileWatched == .seconds(interval))
            for metric in await Hour.atNow.metrics(of: source) {
                let times = await Hour.atNow.points(of: metric, since: .distantPast).map(\.time)
                let steps = Set(zip(times, times.dropFirst()).map { $1.timeIntervalSince($0) })
                #expect(steps == [TimeInterval(interval)])
            }
        }
    }

    // MARK: - Figures that depend on each other

    @Test func `the processor's shares add up at every second`() async throws {
        let usage = try await Self.values(CPUMetric.usage)
        let user = try await Self.values(CPUMetric.user)
        let system = try await Self.values(CPUMetric.system)
        let cores = try await Array(0 ..< 12).asyncMap { core in
            try await (
                usage: Self.values(CPUMetric.coreUsage, .index(core)),
                user: Self.values(CPUMetric.coreUser, .index(core)),
                system: Self.values(CPUMetric.coreSystem, .index(core))
            )
        }
        var wrong = 0
        for second in usage.indices {
            let mean = cores.reduce(0) { $0 + $1.usage[second] } / 12
            let partsAddUp = cores.allSatisfy { abs($0.usage[second] - $0.user[second] - $0.system[second]) < 1e-12 }
            let inRange = cores.allSatisfy { (0 ... 1).contains($0.usage[second]) }
            if abs(usage[second] - user[second] - system[second]) > 1e-12 || abs(mean - usage[second]) > 1e-12
                || !partsAddUp || !inRange
            {
                wrong += 1
            }
        }
        #expect(wrong == 0)
        #expect(await Hour.atNow.metrics(of: "cpu").count == 3 + 12 * 3 + 3)
    }

    @Test func `memory is counted in whole pages and its share is used over installed memory`() async throws {
        let installed = try await Double(Hour.facts(MemoryFacts.self).physicalMemory)
        #expect(installed == 24 * Self.gibibyte)
        let used = try await Self.values(MemoryMetric.used)
        let share = try await Self.values(MemoryMetric.usedShare)
        let free = try await Self.values(MemoryMetric.free)
        let parts = try await [MemoryMetric.app, MemoryMetric.wired, MemoryMetric.compressed].asyncMap {
            try await Self.values($0)
        }
        for name in [
            MemoryMetric.used,
            MemoryMetric.app,
            MemoryMetric.wired,
            MemoryMetric.compressed,
            MemoryMetric.cached,
            MemoryMetric.free,
        ] {
            #expect(try await Self.values(name).allSatisfy { $0.truncatingRemainder(dividingBy: Self.page) == 0 })
        }
        for second in used.indices {
            #expect(share[second] == used[second] / installed)
            #expect(used[second] + free[second] <= installed)
            #expect(parts.reduce(0) { $0 + $1[second] } <= installed)
        }
        #expect(try await Self.values(MemoryMetric.swapUsed).allSatisfy { $0 == 0 })
        #expect(try await Self.values(MemoryMetric.swapTotal).allSatisfy { $0 == 0 })
        #expect(try await Self.values(MemoryMetric.pressure)
            .allSatisfy { $0 == Double(MemoryPressure.normal.rawValue) })
    }

    @Test func `used, free and cached memory are the installed memory and its purgeable pages at every second`()
        async throws
    {
        // Purgeable pages are counted in both used and cached memory, so the three together are the installed memory
        // and the purgeable pages: never less than installed memory (vitals/memory.md §3). Live Macs held 0.3 to
        // 0.6% of installed memory in purgeable pages.
        let installed = try await Double(Hour.facts(MemoryFacts.self).physicalMemory)
        let used = try await Self.values(MemoryMetric.used)
        let free = try await Self.values(MemoryMetric.free)
        let cached = try await Self.values(MemoryMetric.cached)
        #expect(used.count == Hour.seconds)
        #expect(free.count == Hour.seconds)
        #expect(cached.count == Hour.seconds)
        let purgeable = used.indices.map { used[$0] + free[$0] + cached[$0] - installed }
        let outside = purgeable.filter { !(0.003 * installed ... 0.006 * installed).contains($0) }
        #expect(outside.isEmpty, "\(outside.count) seconds hold purgeable pages outside 0.3 to 0.6% of installed")
    }

    @Test func `the network totals are the Wi-Fi interface's, and each counter moves by its rate`() async throws {
        for (counter, rate, total, totalRate) in [
            (
                NetworkMetrics.interfaceReceived,
                NetworkMetrics.interfaceReceivedRate,
                NetworkMetrics.received,
                NetworkMetrics.receivedRate
            ),
            (
                NetworkMetrics.interfaceSent,
                NetworkMetrics.interfaceSentRate,
                NetworkMetrics.sent,
                NetworkMetrics.sentRate
            ),
        ] {
            let counts = try await Self.values(counter, Self.en0)
            let rates = try await Self.values(rate, Self.en0)
            #expect(try await Self.values(total) == counts)
            #expect(try await Self.values(totalRate) == rates)
            Self.expectSteps(of: counts, matching: rates)
            try await Self.expectSteps(of: Self.values(counter, Self.lo0), matching: Self.values(rate, Self.lo0))
        }
        // Every byte sent over loopback is received over it.
        #expect(try await Self.values(NetworkMetrics.interfaceReceived, Self.lo0)
            == Self.values(NetworkMetrics.interfaceSent, Self.lo0))
        #expect(try await Self.values(NetworkMetrics.connectivity)
            .allSatisfy { $0 == Double(NetworkConnectivity.connected.rawValue) })
        for flag in [NetworkMetrics.expensive, NetworkMetrics.constrained] {
            #expect(try await Self.values(flag).allSatisfy { $0 == Double(NetworkPathFlag.doesNotHold.rawValue) })
        }
    }

    @Test func `disk activity totals are the drives' sums, and each counter moves by its rate`() async throws {
        let drives = try await Hour.facts(DiskIOFacts.self).drives
        #expect(drives.allSatisfy { $0.isCountedInTotal })
        for (rate, counter, total) in [
            (DiskIOMetrics.driveReadRate, DiskIOMetrics.driveRead, DiskIOMetrics.readRate),
            (DiskIOMetrics.driveWriteRate, DiskIOMetrics.driveWrite, DiskIOMetrics.writeRate),
        ] {
            let rates = try await drives.asyncMap { try await Self.values(rate, $0.instance) }
            for (drive, driveRates) in zip(drives, rates) {
                try await Self.expectSteps(of: Self.values(counter, drive.instance), matching: driveRates)
            }
            let totals = try await Self.values(total)
            #expect(totals.indices.allSatisfy { second in totals[second] == rates.reduce(0) { $0 + $1[second] } })
        }
    }

    @Test func `each volume's used space is its total less its free space`() async throws {
        for volume in try await Hour.facts(DiskSpaceFacts.self).volumes {
            let total = try await Self.values(DiskSpaceMetrics.total, volume.instance)
            let free = try await Self.values(DiskSpaceMetrics.free, volume.instance)
            let available = try await Self.values(DiskSpaceMetrics.available, volume.instance)
            let used = try await Self.values(DiskSpaceMetrics.used, volume.instance)
            for second in total.indices {
                #expect(used[second] == total[second] - free[second])
                #expect(free[second] <= available[second] && available[second] <= total[second])
            }
        }
    }

    @Test func `the battery runs down in whole percents, with the estimate in whole minutes`() async throws {
        let charge = try await Self.values(BatteryMetric.charge)
        #expect(charge.allSatisfy { abs($0 * 100 - ($0 * 100).rounded()) < 1e-9 })
        #expect(zip(charge, charge.dropFirst()).allSatisfy { $1 <= $0 })
        #expect(charge.first == 0.94)
        #expect(try await Self.values(BatteryMetric.timeToEmpty)
            .allSatisfy { $0.truncatingRemainder(dividingBy: 60) == 0 })
        #expect(try await Self.values(BatteryMetric.state).allSatisfy { $0 == Double(BatteryState.onBattery.rawValue) })
        #expect(try await Self.values(PowerMetric.supply).allSatisfy { $0 == Double(PowerSupply.battery.rawValue) })
        #expect(try await Self.values(PowerMetric.lowPowerMode)
            .allSatisfy { $0 == Double(LowPowerMode.disabled.rawValue) })
        // Not while on battery; and the sign of the current while discharging is still to be verified on a real Mac
        // (vitals/battery.md), so demo mode states none.
        for name in [BatteryMetric.timeToFull, BatteryMetric.current, PowerMetric.adapterRating] {
            let points = await Hour.atNow.points(of: MetricID(name), since: .distantPast)
            #expect(!points.isEmpty)
            #expect(points.allSatisfy { $0.value == .unknown(.notReported) })
        }
    }

    @Test func `the power drawn changes once a minute, as the system's figure does, and rises with the install`(
    ) async throws {
        let draw = try await Self.values(PowerMetric.draw)
        // Read every five seconds, oldest first and "now" last, so a minute's figure is served twelve times.
        let minutes = stride(from: draw.count - 1, to: 11, by: -12).map { draw[($0 - 11) ... $0] }
        #expect(minutes.count >= 59)
        #expect(minutes.allSatisfy { Set($0.dropLast()).count == 1 })
        #expect(Set(draw).count > 50)
        #expect(draw.last == 14.2)
        #expect(try #require(draw.max()) > 24)
        // A battery of about 91 Wh at 16% an hour gives about 14.6 W.
        let mean = draw.reduce(0, +) / Double(draw.count)
        #expect((13.5 ... 16).contains(mean), "\(mean)")
    }

    // MARK: - Facts

    @Test func `the facts describe the Mac of the copy guide`() async throws {
        let cpu = try await Hour.facts(CPUFacts.self)
        #expect(cpu.logicalCores == .known(12))
        let levels = try #require(cpu.levels.knownValue)
        #expect(levels.map(\.physicalCores) == [.known(8), .known(4)])
        let interfaces = try await Hour.facts(NetworkFacts.self).interfaces
        #expect(interfaces.map(\.name.untrusted) == ["en0", "lo0"])
        #expect(interfaces.map(\.kind) == [.known(.wifi), .known(.other)])
        #expect(interfaces.first?.ipv4Addresses.map(\.text) == ["192.168.1.24"])
        let volumes = try await Hour.facts(DiskSpaceFacts.self).volumes
        #expect(volumes.compactMap { $0.name.knownValue?.untrusted } == ["Macintosh HD", "Backup"])
        #expect(volumes.map(\.isStartup) == [.known(true), .known(false)])
        #expect(volumes.allSatisfy { $0.isLocal })
        let drives = try await Hour.facts(DiskIOFacts.self).drives
        #expect(drives.map(\.location) == [.known(.builtIn), .known(.external)])
    }

    // MARK: - Helpers

    /// Every value of a metric in the hour, oldest first. Every one must be known.
    static func values(_ name: MetricName, _ instance: MetricInstance? = nil) async throws -> [Double] {
        let points = await Hour.atNow.points(of: MetricID(name, instance: instance), since: .distantPast)
        try #require(!points.isEmpty, "No points of \(name.text)")
        return try points.map { try #require($0.value.knownValue, "\(name.text) has an unknown reading") }
    }

    /// A counter read every second rises by exactly its rate's reading at each read.
    static func expectSteps(of counts: [Double], matching rates: [Double]) {
        #expect(counts.count == rates.count)
        for second in counts.indices.dropFirst() {
            #expect(counts[second] - counts[second - 1] == rates[second])
        }
    }
}
