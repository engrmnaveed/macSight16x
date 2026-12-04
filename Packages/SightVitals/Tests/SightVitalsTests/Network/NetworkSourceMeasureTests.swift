// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures the network source on this Mac and checks it against the system's own tools. It runs only when asked
/// for, and prints its results; docs/engineering/vitals/network.md has the figures:
///
///     SIGHT_MEASURE=network swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter NetworkSourceMeasureTests
///
/// It makes traffic on the loopback interface only, and runs `netstat -ibn`, which looks up no names.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "network"))
struct NetworkSourceMeasureTests {
    static let clock = ContinuousClock()

    /// The average wall time and CPU time of one call to `work`, over `count` calls. The CPU time is the whole
    /// process's: an awaited call can resume on another thread, and work the source hands to its own queues counts.
    static func cost(_ label: String, count: Int, _ work: () async throws -> Void) async rethrows {
        let cpuStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let start = clock.now
        for _ in 0 ..< count {
            try await work()
        }
        let wall = (clock.now - start) / count
        let cpu = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpuStart) / Double(count) / 1000
        print("| \(label) | \(count) | \(wall.formatted(.units(allowed: [.microseconds]))) | \(cpu.rounded()) µs |")
    }

    @Test func `one read costs little`() async throws {
        let source = NetworkSource()
        let interfaces = try #require(NetworkCounterReader.read())
        var listed: [ObservedString: NetworkInterfaceKind] = [:]
        if case let .known(answer) = await NetworkKindReader.read() {
            listed = answer
        }
        let snapshot = NetworkSnapshot(
            interfaces: interfaces,
            kinds: NetworkInterfaceKind.kinds(of: interfaces, answered: Set(interfaces.map(\.name)), listed: listed)
        )
        _ = try await source.sample(context: NetworkSourceTests.first)
        await source.waitForKinds()
        print("Network source cost, \(interfaces.count) interfaces. CPU time is the whole test process's.")
        print("| Step | Calls | Wall time per call | CPU time per call |")
        print("|---|---|---|---|")
        await Self.cost("Counter read (interface MIB, every row)", count: 5000) { _ = NetworkCounterReader.read() }
        await Self.cost("Readings from two snapshots", count: 5000) {
            _ = NetworkReadings.make(current: snapshot, previous: snapshot, elapsed: .seconds(1), path: nil)
        }
        try await Self.cost("Whole read, one a second (System Configuration every 60th, beside it)", count: 5000) {
            _ = try await source.sample(context: NetworkSourceTests.next)
        }
        await Self.cost("System Configuration kinds", count: 50) { _ = await NetworkKindReader.read() }
        try await Self.cost("Facts", count: 500) { _ = try await source.interfaces() }
    }

    @Test func `the counters agree with netstat`() throws {
        let before = try #require(NetworkCounterReader.read())
        let netstat = try Self.netstat()
        let after = try #require(NetworkCounterReader.read())
        let earlier = Dictionary(uniqueKeysWithValues: before.map { ($0.name.untrusted, $0) })
        let later = Dictionary(uniqueKeysWithValues: after.map { ($0.name.untrusted, $0) })

        print("Counters against netstat -ibn, read between two reads of the source (bytes)")
        print("| Interface | Received, source before | Received, netstat | Received, source after |"
            + " Sent, source before | Sent, netstat | Sent, source after | Within |")
        print("|---|---|---|---|---|---|---|---|")
        #expect(Set(netstat.keys) == Set(later.keys))
        for name in netstat.keys.sorted() {
            guard let row = netstat[name], let first = earlier[name], let last = later[name] else { continue }
            let within = (first.received ... last.received).contains(row.received)
                && (first.sent ... last.sent).contains(row.sent)
            print("| \(name) | \(first.received) | \(row.received) | \(last.received) |"
                + " \(first.sent) | \(row.sent) | \(last.sent) | \(within ? "yes" : "no") |")
            #expect(within, "\(name)")
        }
    }

    @Test func `the loopback rate agrees with a known transfer`() async throws {
        let source = NetworkSource()
        let loopback = try MetricInstance.named(NetworkSourceTests.loopbackName())
        print("Loopback rate against a known TCP transfer over 127.0.0.1")
        print("| Transfer | Time between reads | Known rate | Received rate (lo0) | Sent rate (lo0) | Difference |")
        print("|---|---|---|---|---|---|")
        for mebibytes in [64, 256, 1024] {
            let total = mebibytes << 20
            let start = Self.clock.now
            _ = try await source.sample(context: SampleContext(time: Date(), sincePrevious: nil, isContinuous: false))
            try await Loopback.transfer(total: total)
            let elapsed = Self.clock.now - start
            let readings = try await source.sample(
                context: SampleContext(time: Date(), sincePrevious: elapsed, isContinuous: true)
            )
            let known = Double(total) / (elapsed / .seconds(1))
            let received = try NetworkSourceTests.value(
                readings[MetricID(NetworkMetrics.interfaceReceivedRate, instance: loopback)]
            )
            let sent = try NetworkSourceTests.value(
                readings[MetricID(NetworkMetrics.interfaceSentRate, instance: loopback)]
            )
            let difference = received / known - 1
            print("| \(mebibytes) MiB | \(elapsed.formatted(.units(allowed: [.milliseconds]))) |"
                + " \(Self.megabytes(known)) | \(Self.megabytes(received)) | \(Self.megabytes(sent)) |"
                + " \((difference * 100).formatted(.number.precision(.fractionLength(2))))% |")
            #expect(abs(difference) < 0.1)
            #expect(abs(sent / known - 1) < 0.1)
        }
    }

    static func megabytes(_ rate: Double) -> String {
        "\((rate / 1_000_000).formatted(.number.precision(.fractionLength(1)))) MB/s"
    }

    /// Each interface's byte counters as `netstat -ibn` prints them: the row whose network is the link
    /// (`<Link#n>`), whose last columns are Ipkts, Ierrs, Ibytes, Opkts, Oerrs, Obytes and Coll. The address
    /// column is empty for some interfaces, so the columns are counted from the end. Addresses are not kept.
    static func netstat() throws -> [String: (received: UInt64, sent: UInt64)] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-ibn"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        var rows: [String: (received: UInt64, sent: UInt64)] = [:]
        let text = try #require(String(bytes: output, encoding: .utf8))
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count >= 10, fields[2].hasPrefix("<Link#"),
                  let received = UInt64(fields[fields.count - 5]), let sent = UInt64(fields[fields.count - 2])
            else { continue }
            let name = String(fields[0]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            rows[name] = (received, sent)
        }
        return rows
    }
}
