// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared

/// `rr` (Dt1): request and reply round trips over TCP on 127.0.0.1, to the lab's port, each with a fixed deadline, one
/// series for each size. Session 2b runs it under each data mode, to see whether a large peek holds back a small
/// request: a timeout is the sign.
enum RoundTrips {
    /// Request and reply sizes, in bytes, one series each.
    static let sizes: [(request: Int, reply: Int)] = [(64, 64), (1024, 1024), (16384, 16384), (262_144, 262_144)]
    static let roundsPerSeries = 50
    static let timeoutNs: UInt64 = 2 * Nanoseconds.second
    /// How long the server waits for each series' connection.
    static let acceptTimeoutNs: UInt64 = 10 * Nanoseconds.second

    static func run(port: UInt16) async -> RoundTripRecord? {
        guard let server = LoopbackSocket.bound(.ipv4, .tcp, port: port) else {
            return nil
        }
        defer { close(server.descriptor) }
        async let served: Void = onThread { serve(server.descriptor) }
        let series = await onThread { sizes.map { ask(port: server.port, request: $0.request, reply: $0.reply) } }
        await served
        return RoundTripRecord(timeoutMs: Nanoseconds.asMilliseconds(timeoutNs), series: series)
    }

    /// The server: for each series, takes its connection and answers each full request with a full reply, until a
    /// request does not come in time.
    static func serve(_ listener: Int32) {
        for size in sizes {
            let connection = LoopbackSocket.accept(listener, untilNs: uptimeNanoseconds() + acceptTimeoutNs)
            guard connection >= 0 else {
                continue
            }
            for _ in 0 ..< roundsPerSeries {
                let deadline = uptimeNanoseconds() + timeoutNs + Nanoseconds.second
                guard LoopbackSocket.receive(connection, count: UInt64(size.request), untilNs: deadline)
                    == UInt64(size.request)
                else {
                    break
                }
                _ = LoopbackSocket.send(connection, count: UInt64(size.reply), untilNs: deadline)
            }
            close(connection)
        }
    }

    /// One series from the client's side. The first round trip that does not finish in time ends it.
    static func ask(port: UInt16, request: Int, reply: Int) -> RoundTripSeries {
        var series = RoundTripSeries(requestBytes: request, replyBytes: reply, planned: roundsPerSeries)
        var histogram = Log2Histogram()
        let connection = LoopbackSocket.connect(.ipv4, .tcp, port: port, untilNs: uptimeNanoseconds() + timeoutNs)
        guard connection >= 0 else {
            series.notRun = roundsPerSeries
            return series
        }
        defer { close(connection) }
        for _ in 0 ..< roundsPerSeries {
            let began = uptimeNanoseconds()
            let deadline = began + timeoutNs
            let sent = LoopbackSocket.send(connection, count: UInt64(request), untilNs: deadline)
            let received = sent == UInt64(request)
                ? LoopbackSocket.receive(connection, count: UInt64(reply), untilNs: deadline) : 0
            guard received == UInt64(reply) else {
                series.timedOut = 1
                break
            }
            series.completed += 1
            histogram.record(uptimeNanoseconds() - began)
        }
        series.notRun = roundsPerSeries - series.completed - series.timedOut
        series.latency = histogram.record
        return series
    }
}
