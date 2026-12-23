// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Lab
@testable import S1Shared
import Testing

/// The lab's transfers on the loopback interface, for real: 127.0.0.1 and ::1 only, on a port the system picks (0), so
/// that tests running at once do not meet. No traffic leaves the Mac.
@Suite(.timeLimit(.minutes(10)))
struct LoopbackTests {
    /// This asks whether every byte moved, not how soon: the lab's own half a second for an echo runs out when a busy
    /// machine starts the server late. A datagram that is lost or cut short is never made good, so it still fails here,
    /// at the ceiling.
    @Test(arguments: [Transport.tcp, .udp], [Family.ipv4, .ipv6])
    func `a transfer moves exactly the planned bytes both ways`(transport: Transport, family: Family) async {
        let record = await Loopback.transfer(
            family, transport, port: 0, echoWithinNs: LabWaits.ceilingNs, doneWithinNs: LabWaits.ceilingNs
        )
        #expect(record.outcome == .completed)
        #expect(record.outSentBytes == record.outPlannedBytes && record.outReceivedBytes == record.outPlannedBytes)
        #expect(record.inSentBytes == record.inPlannedBytes && record.inReceivedBytes == record.inPlannedBytes)
        #expect(record.outPlannedBytes == (transport == .tcp ? 8 << 20 : 512 * 1024))
        #expect(record.datagramsEchoed == (transport == .udp ? Loopback.udpDatagrams : 0))
        #expect(record.bytesPerSecond > 0 && record.elapsedNs > 0)
    }

    @Test func `a port that is taken fails the setup, and nothing is sent`() async throws {
        let holder = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
        defer { close(holder.descriptor) }
        // SO_REUSEADDR lets a second socket bind a port in TIME_WAIT, not one that is listening.
        let record = await Loopback.transfer(.ipv4, .tcp, port: holder.port)
        #expect(record.outcome == .setupFailed)
        #expect(record.outSentBytes == 0)
    }

    @Test func `the lab binds the loopback address only, never a wildcard`() throws {
        for family in [Family.ipv4, .ipv6] {
            let bound = try #require(LoopbackSocket.bound(family, .tcp, port: 0))
            defer { close(bound.descriptor) }
            var storage = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            _ = withUnsafeMutablePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(bound.descriptor, $0, &length) }
            }
            let bytes = withUnsafeBytes(of: &storage) { Array($0) }
            if family == .ipv4 {
                #expect(Array(bytes[4 ..< 8]) == [127, 0, 0, 1])
            } else {
                #expect(Array(bytes[8 ..< 24]) == [UInt8](repeating: 0, count: 15) + [1])
            }
        }
    }

    /// Whether every round trip is made, not how fast: the lab's own two seconds run out before a busy machine has
    /// started the server.
    @Test func `round trips of every size complete, with no timeout`() async {
        let record = await RoundTrips.run(
            port: 0, roundWithinNs: LabWaits.roundCeilingNs, acceptWithinNs: LabWaits.roundCeilingNs
        )
        #expect(record?.series.count == RoundTrips.sizes.count)
        for series in record?.series ?? [] {
            #expect(series.completed == RoundTrips.roundsPerSeries, "\(series.requestBytes)")
            #expect(series.timedOut == 0 && series.notRun == 0)
            #expect(series.latency.count == UInt64(RoundTrips.roundsPerSeries))
        }
    }

    @Test func `a round trip whose reply does not come in time ends its series`() async throws {
        // A server that takes the connection and never answers.
        let silent = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
        defer { close(silent.descriptor) }
        let series = await onThread { RoundTrips.ask(port: silent.port, request: 64, reply: 64) }
        #expect(series.completed == 0)
        #expect(series.timedOut == 1)
        #expect(series.notRun == RoundTrips.roundsPerSeries - 1)
    }

    @Test func `the server takes the children's connections, and spawn counts how each child ended`() async throws {
        struct Children: Spawn.ChildRunner {
            let port: UInt16
            func runChild(timeoutNs _: UInt64) -> (ChildOutcome, UInt64) {
                (Spawn.child(port: port) ? .exitedCleanly : .exitedWithFailure, 1000)
            }
        }
        let server = try #require(AcceptingServer(port: 0))
        let bound = uptimeNanoseconds() + LabWaits.ceilingNs
        async let accepted = onThread { server.serve(untilNs: bound) }
        let record = await onThread { Spawn.children(5, runner: Children(port: server.port)) }
        #expect(await onThread { LabWaits.serverHasTakenAll(on: server.port) })
        server.stop()
        #expect(record.exitedCleanly == 5)
        // The five children's, and the one that waited for them.
        #expect(await accepted == 6)
        #expect(record.childNs.count == 5)
    }

    @Test func `spawn counts every way a child can end, and times all but those not started`() {
        struct Table: Spawn.ChildRunner {
            func runChild(timeoutNs: UInt64) -> (ChildOutcome, UInt64) {
                #expect(timeoutNs == Spawn.childTimeoutNs)
                return (.timedOut, timeoutNs)
            }
        }
        let record = Spawn.children(3, runner: Table())
        #expect(record.timedOut == 3 && record.exitedCleanly == 0)
        #expect(record.childNs.maxNs == Spawn.childTimeoutNs)
    }
}
