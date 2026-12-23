// SPDX-License-Identifier: Apache-2.0

import Darwin
@testable import S1Shared

/// `loopback` (questions 11 and 12): transfers of fixed sizes between the lab's own client and server on the loopback
/// interface, TCP and UDP, over IPv4 and IPv6, to the lab's port. Each gives exact byte counts in both directions, so
/// that the filter's close reports can be read against them, and the rate.
enum Loopback {
    /// What one TCP transfer sends out, then back.
    static let tcpOutBytes: UInt64 = 8 << 20
    static let tcpInBytes: UInt64 = 1 << 20
    /// UDP: datagrams sent one at a time, each echoed before the next.
    static let udpDatagrams = 512
    static let udpDatagramBytes = 1024
    /// How long one datagram's echo may take.
    static let udpEchoTimeoutNs: UInt64 = 500 * Nanoseconds.millisecond
    /// The most one transfer may take, from the first connection to the last byte.
    static let transferTimeoutNs: UInt64 = 30 * Nanoseconds.second

    /// The four transfers, one after the other, to `port`.
    static func run(port: UInt16) async -> LoopbackRecord {
        var transfers: [TransferRecord] = []
        for transport in [Transport.tcp, .udp] {
            for family in [Family.ipv4, .ipv6] {
                await transfers.append(transfer(family, transport, port: port))
            }
        }
        return LoopbackRecord(port: Int(port), transfers: transfers)
    }

    /// One transfer, to `port`. The lab measures with the two limits above; a test that asks what moved, and not how
    /// fast, gives a slow machine longer ones.
    static func transfer(
        _ family: Family, _ transport: Transport, port: UInt16,
        echoWithinNs: UInt64 = udpEchoTimeoutNs, doneWithinNs: UInt64 = transferTimeoutNs
    ) async -> TransferRecord {
        var record = TransferRecord(family: family, transport: transport, outcome: .setupFailed)
        guard let server = LoopbackSocket.bound(family, transport, port: port) else {
            return record
        }
        let deadline = uptimeNanoseconds() + doneWithinNs
        let began = uptimeNanoseconds()
        if transport == .tcp {
            record.outPlannedBytes = tcpOutBytes
            record.inPlannedBytes = tcpInBytes
            async let served = onThread { serveTCP(server.descriptor, untilNs: deadline) }
            let client = await onThread { sendTCP(family, port: server.port, untilNs: deadline) }
            let (outReceived, inSent) = await served
            record.outSentBytes = client.sent
            record.inReceivedBytes = client.received
            record.outReceivedBytes = outReceived
            record.inSentBytes = inSent
            record.outcome = client.connected ? .short : .setupFailed
        } else {
            record.datagramsPlanned = udpDatagrams
            record.outPlannedBytes = UInt64(udpDatagrams * udpDatagramBytes)
            record.inPlannedBytes = record.outPlannedBytes
            async let served = onThread { echoUDP(server.descriptor, untilNs: deadline) }
            let client = await onThread {
                sendUDP(family, port: server.port, echoWithinNs: echoWithinNs, untilNs: deadline)
            }
            let (outReceived, inSent) = await served
            record.outSentBytes = client.sent
            record.inReceivedBytes = client.received
            record.datagramsEchoed = client.echoed
            record.outReceivedBytes = outReceived
            record.inSentBytes = inSent
            record.outcome = client.connected ? .short : .setupFailed
        }
        close(server.descriptor)
        record.elapsedNs = uptimeNanoseconds() - began
        record.bytesPerSecond = Rate.perSecond(
            record.outReceivedBytes + record.inReceivedBytes,
            elapsedNs: record.elapsedNs
        )
        if record.outcome == .short, record.outReceivedBytes == record.outPlannedBytes,
           record.inReceivedBytes == record.inPlannedBytes
        {
            record.outcome = .completed
        }
        return record
    }

    /// What the lab's client did in one transfer.
    struct ClientSide: Sendable {
        var connected = false
        var sent: UInt64 = 0
        var received: UInt64 = 0
        var echoed = 0
    }

    /// The server's side of a TCP transfer: takes one connection, reads what was planned, then sends back what was
    /// planned. Gives the bytes read and the bytes sent.
    static func serveTCP(_ listener: Int32, untilNs deadline: UInt64) -> (UInt64, UInt64) {
        let connection = LoopbackSocket.accept(listener, untilNs: deadline)
        guard connection >= 0 else {
            return (0, 0)
        }
        defer { close(connection) }
        let received = LoopbackSocket.receive(connection, count: tcpOutBytes, untilNs: deadline)
        let sent = LoopbackSocket.send(connection, count: tcpInBytes, untilNs: deadline)
        return (received, sent)
    }

    static func sendTCP(_ family: Family, port: UInt16, untilNs deadline: UInt64) -> ClientSide {
        var side = ClientSide()
        let connection = LoopbackSocket.connect(family, .tcp, port: port, untilNs: deadline)
        guard connection >= 0 else {
            return side
        }
        defer { close(connection) }
        side.connected = true
        side.sent = LoopbackSocket.send(connection, count: tcpOutBytes, untilNs: deadline)
        side.received = LoopbackSocket.receive(connection, count: tcpInBytes, untilNs: deadline)
        return side
    }

    /// The server's side of a UDP transfer: echoes each datagram to where it came from, until it has seen as many as
    /// were planned or the deadline comes. Gives the bytes read and the bytes sent.
    static func echoUDP(_ socket: Int32, untilNs deadline: UInt64) -> (UInt64, UInt64) {
        var buffer = [UInt8](repeating: 0, count: udpDatagramBytes)
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var seen = 0
        while seen < udpDatagrams, uptimeNanoseconds() < deadline {
            guard LoopbackSocket.wait(socket, for: Int16(POLLIN), untilNs: deadline) else {
                continue
            }
            var source = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let read = buffer.withUnsafeMutableBytes { bytes in
                withUnsafeMutablePointer(to: &source) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(socket, bytes.baseAddress, bytes.count, 0, $0, &length)
                    }
                }
            }
            guard read > 0 else {
                continue
            }
            seen += 1
            received += UInt64(read)
            let written = buffer.withUnsafeBytes { bytes in
                withUnsafePointer(to: &source) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(socket, bytes.baseAddress, read, 0, $0, length)
                    }
                }
            }
            sent += UInt64(max(0, written))
        }
        return (received, sent)
    }

    /// The client's side of a UDP transfer: sends each datagram and waits for its echo, `echoWithinNs` at most.
    static func sendUDP(
        _ family: Family, port: UInt16, echoWithinNs: UInt64, untilNs deadline: UInt64
    ) -> ClientSide {
        var side = ClientSide()
        let socket = LoopbackSocket.connect(family, .udp, port: port, untilNs: deadline)
        guard socket >= 0 else {
            return side
        }
        defer { close(socket) }
        side.connected = true
        for _ in 0 ..< udpDatagrams where uptimeNanoseconds() < deadline {
            let sent = LoopbackSocket.send(socket, count: UInt64(udpDatagramBytes), untilNs: deadline)
            side.sent += sent
            let echo = min(deadline, uptimeNanoseconds() + echoWithinNs)
            let received = LoopbackSocket.receive(socket, count: UInt64(udpDatagramBytes), untilNs: echo)
            side.received += received
            if received == UInt64(udpDatagramBytes) {
                side.echoed += 1
            }
        }
        return side
    }
}
