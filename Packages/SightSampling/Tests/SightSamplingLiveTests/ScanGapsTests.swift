// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightNet
import SightSampling
import Synchronization
import Testing

/// What the provider sees of short connections at each interval: spike S7 §4.4's loopback load, checked exactly
/// against the times the provider's looks read the sockets. The test opens every connection itself, to a listener of
/// its own on 127.0.0.1, and the provider lists the test process alone. It notes, on the continuous clock, when each
/// look's reads began and ended and when each connection was opened and closed, and holds the provider to two rules:
/// no connection alive across a whole look's reads goes unreported, and no connection is reported that was never alive
/// during any look's reads. It also prints the share missed of each lifetime, against the model that a connection
/// living L seconds is missed with a look every T seconds with the chance max(0, 1 − L / T). It prints counts and times
/// only, and runs only when asked for, in a release build:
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

    /// When one planned connection was opened and closed: surely alive from `connected` to `closing`, and perhaps
    /// alive from `connecting` to `closed`. `nil` times for one that could not be opened.
    struct Lifespan {
        var planned: Planned
        var connecting: ContinuousClock.Instant
        var connected: ContinuousClock.Instant?
        var closing: ContinuousClock.Instant?
        var closed: ContinuousClock.Instant?
    }

    /// What one run at an interval gave: when each connection was open, the local ports of those the provider
    /// reported, and when each look read.
    struct Run {
        var spans: [Lifespan]
        var seen: Set<UInt16>
        var windows: [ReadWindow]
    }

    /// What the exact check found.
    struct Check {
        var opened = 0
        var aliveAcrossALookUnreported = 0
        var reportedNeverAlive = 0
    }

    @Test(.enabled(if: Measure.asked == "scan-gaps"), .timeLimit(.minutes(30)))
    func `no connection alive across a look goes unreported, and none is reported that was never alive`(
    ) async throws {
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 120)
        let perBucket = Measure.setting("SIGHT_MEASURE_PER_BUCKET", default: 100)
        print("scan-gaps: \(perBucket) loopback connections of each lifetime over \(seconds) s, at each interval")
        print("scan-gaps: | Lifetime | Interval | Opened | Missed | Theory |")
        var basePort: UInt16 = 31000
        for (interval, attention) in [(1.0, Attention(isWatched: true, focus: [])), (5.0, Attention.background)] {
            let plan = Self.plan(seconds: seconds, perBucket: perBucket, basePort: basePort)
            basePort += UInt16(clamping: plan.count + 100)
            let run = try await Self.run(plan, attention: attention)
            let (spans, seen, windows) = (run.spans, run.seen, run.windows)
            for (index, lifetime) in Self.lifetimes.enumerated() {
                let opened = spans.filter { $0.planned.bucket == index && $0.connected != nil }
                let missed = opened.count { !seen.contains($0.planned.port) }
                print(String(
                    format: "scan-gaps: | %.2f s | %.0f s | %d | %.1f%% | %.0f%% |",
                    lifetime, interval, opened.count,
                    opened.isEmpty ? 0 : Double(missed) / Double(opened.count) * 100,
                    max(0, 1 - lifetime / interval) * 100
                ))
            }
            let check = Self.check(spans, seen: seen, windows: windows)
            print(String(
                format: "scan-gaps: at %.0f s, %d looks: of %d connections, %d alive across a look and unreported, "
                    + "%d reported but never alive during a look",
                interval, windows.count, check.opened, check.aliveAcrossALookUnreported, check.reportedNeverAlive
            ))
            #expect(check.opened > 0)
            #expect(check.aliveAcrossALookUnreported == 0)
            #expect(check.reportedNeverAlive == 0)
        }
    }

    /// The exact check: a connection surely alive throughout a look's reads must be reported, and one reported must
    /// have been perhaps alive at some moment of a look's reads.
    static func check(_ spans: [Lifespan], seen: Set<UInt16>, windows: [ReadWindow]) -> Check {
        var check = Check()
        for span in spans {
            guard let connected = span.connected, let closing = span.closing, let closed = span.closed else { continue }
            check.opened += 1
            let isSeen = seen.contains(span.planned.port)
            let acrossALook = windows.contains { connected < $0.start && closing > $0.end }
            let duringALook = windows.contains { span.connecting <= $0.end && closed >= $0.start }
            if acrossALook, !isSeen {
                check.aliveAcrossALookUnreported += 1
            }
            if isSeen, !duringALook {
                check.reportedNeverAlive += 1
            }
        }
        return check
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

    /// Opens the planned connections while a provider over the test process alone looks with `attention`: when each
    /// was open, the local ports of the connections the provider reported, and when each look read.
    static func run(_ plan: [Planned], attention: Attention) async throws -> Run {
        let reads = TimedReads()
        let provider = Measure.provider(over: OwnTree(), queue: reads)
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
        let spans = await open(plan, to: port)
        try await Task.sleep(for: .seconds(6))
        await provider.switchOff()
        // Let the stream deliver the last look's events before it is read.
        try await Task.sleep(for: .milliseconds(200))
        watcher.cancel()
        let looks = await provider.looksCompleted
        let reasons = gaps.withLock { $0 }.map { "\($0)" }.joined(separator: ", ")
        print("scan-gaps: \(looks) looks; gaps sent: \(reasons.isEmpty ? "none" : reasons)")
        // Shut down first, so the accepting thread's call returns.
        shutdown(listener, SHUT_RDWR)
        close(listener)
        return Run(spans: spans, seen: seenPorts.withLock { $0 }, windows: reads.recorded)
    }

    /// Opens each planned connection at its moment and closes it after its lifetime, noting when.
    static func open(_ plan: [Planned], to port: UInt16) async -> [Lifespan] {
        await withTaskGroup(of: Lifespan.self) { group in
            for item in plan {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(Int(item.start * 1000)))
                    var span = Lifespan(planned: item, connecting: ContinuousClock.now)
                    guard let client = try? connect(from: item.port, to: port) else { return span }
                    span.connected = ContinuousClock.now
                    try? await Task.sleep(for: .milliseconds(Int(lifetimes[item.bucket] * 1000)))
                    span.closing = ContinuousClock.now
                    close(client)
                    span.closed = ContinuousClock.now
                    return span
                }
            }
            var spans: [Lifespan] = []
            for await span in group {
                spans.append(span)
            }
            return spans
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
