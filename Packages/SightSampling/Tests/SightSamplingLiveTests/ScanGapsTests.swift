// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightNet
import SightSampling
import Synchronization
import Testing

/// How many short connections the provider sees at each interval: spike S7 §4.4's loopback load, against the model
/// that a connection living L seconds is missed with a look every T seconds with the chance max(0, 1 − L / T). The
/// test opens every connection itself, to a listener of its own on 127.0.0.1, and the provider lists the test process
/// alone. It prints counts and times only, and runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=scan-gaps swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ScanGapsTests
///
/// `SIGHT_MEASURE_SECONDS` sets each run at an interval (120), `SIGHT_MEASURE_PER_BUCKET` the connections of each
/// lifetime (100). The figures in docs/engineering/architecture.md §16.9 come from here.
@Suite(.serialized, .tags(.live))
struct ScanGapsTests {
    static let lifetimes: [Double] = [0.05, 0.1, 0.25, 0.5, 1, 2, 3, 5, 10]

    /// One connection the test opens: its lifetime's place, when it opens, and the local port it opens from.
    struct Planned {
        var bucket: Int
        var start: Double
        var port: UInt16
    }

    @Test(.enabled(if: Measure.asked == "scan-gaps"), .timeLimit(.minutes(30)))
    func `short connections the provider sees at each interval, against max(0, 1 - L / T)`() async throws {
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 120)
        let perBucket = Measure.setting("SIGHT_MEASURE_PER_BUCKET", default: 100)
        print("scan-gaps: \(perBucket) loopback connections of each lifetime over \(seconds) s, at each interval")
        print("scan-gaps: | Lifetime | Interval | Opened | Missed | Theory |")
        var basePort: UInt16 = 31000
        for (interval, attention) in [(1.0, Attention(isWatched: true, focus: [])), (5.0, Attention.background)] {
            let plan = Self.plan(seconds: seconds, perBucket: perBucket, basePort: basePort)
            basePort += UInt16(clamping: plan.count + 100)
            let (opened, seen) = try await Self.run(plan, attention: attention)
            for (index, lifetime) in Self.lifetimes.enumerated() {
                let missed = opened[index] - seen[index]
                print(String(
                    format: "scan-gaps: | %.2f s | %.0f s | %d | %.1f%% | %.0f%% |",
                    lifetime, interval, opened[index],
                    opened[index] > 0 ? Double(missed) / Double(opened[index]) * 100 : 0,
                    max(0, 1 - lifetime / interval) * 100
                ))
            }
            #expect(opened.reduce(0, +) > 0)
        }
    }

    /// `perBucket` connections of each lifetime, each at a random moment of the run, each from its own local port.
    static func plan(seconds: Int, perBucket: Int, basePort: UInt16) -> [Planned] {
        var generator = SystemRandomNumberGenerator()
        var plan: [Planned] = []
        for (bucket, lifetime) in lifetimes.enumerated() {
            for index in 0 ..< perBucket {
                let start = Double.random(in: 0 ... max(0, Double(seconds) - lifetime), using: &generator)
                plan.append(Planned(bucket: bucket, start: start, port: basePort + UInt16(bucket * perBucket + index)))
            }
        }
        return plan
    }

    /// Opens the planned connections while a provider over the test process alone looks with `attention`: how many
    /// of each lifetime were opened, and how many the provider reported.
    static func run(_ plan: [Planned], attention: Attention) async throws -> (opened: [Int], seen: [Int]) {
        let provider = Measure.provider(over: OwnTree())
        let seenPorts = Mutex<Set<UInt16>>([])
        let gaps = Mutex<[GapReason]>([])
        let events: AsyncStream<ConnectionEvent> = provider.events()
        let watcher = Task {
            for await event in events {
                if case let .appeared(connection) = event, case let .known(local) = connection.local {
                    seenPorts.withLock { _ = $0.insert(local.port) }
                }
                if case let .gap(gap) = event {
                    gaps.withLock { $0.append(gap.reason) }
                }
            }
        }
        let (listener, port) = try Loopback.listener()
        let acceptor = Thread {
            while case let accepted = accept(listener, nil, nil), accepted >= 0 {
                close(accepted)
            }
        }
        acceptor.start()
        await provider.setConnectionAttention(attention)
        await provider.switchOn()
        let opened = await open(plan, to: port)
        try await Task.sleep(for: .seconds(6))
        await provider.switchOff()
        watcher.cancel()
        let looks = await provider.looksCompleted
        let reasons = gaps.withLock { $0 }.map { "\($0)" }.joined(separator: ", ")
        print("scan-gaps: \(looks) looks; gaps sent: \(reasons.isEmpty ? "none" : reasons)")
        // Shut down first, so the accepting thread's call returns.
        shutdown(listener, SHUT_RDWR)
        close(listener)
        let seen = seenPorts.withLock { $0 }
        var seenCounts = [Int](repeating: 0, count: lifetimes.count)
        for item in plan where seen.contains(item.port) {
            seenCounts[item.bucket] += 1
        }
        return (opened, seenCounts)
    }

    /// Opens each planned connection at its moment and closes it after its lifetime; how many of each opened.
    static func open(_ plan: [Planned], to port: UInt16) async -> [Int] {
        await withTaskGroup(of: (Int, Bool).self) { group in
            for item in plan {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(Int(item.start * 1000)))
                    guard let client = try? connect(from: item.port, to: port) else { return (item.bucket, false) }
                    try? await Task.sleep(for: .milliseconds(Int(lifetimes[item.bucket] * 1000)))
                    close(client)
                    return (item.bucket, true)
                }
            }
            var counts = [Int](repeating: 0, count: lifetimes.count)
            for await (bucket, didOpen) in group where didOpen {
                counts[bucket] += 1
            }
            return counts
        }
    }

    /// A TCP socket bound to `localPort` on 127.0.0.1 and connected to `port` there.
    static func connect(from localPort: UInt16, to port: UInt16) throws -> Int32 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Loopback.Failure.call("socket", errno) }
        var local = Loopback.ipv4(port: localPort)
        let bound = withUnsafePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        var remote = Loopback.ipv4(port: port)
        let joined = withUnsafePointer(to: &remote) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, joined == 0 else {
            close(descriptor)
            throw Loopback.Failure.call("bind or connect", errno)
        }
        return descriptor
    }
}
