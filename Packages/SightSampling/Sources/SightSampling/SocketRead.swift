// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The rules that make one reading of a process's sockets from the system's calls (architecture §16.9).
///
/// Pure: it calls only what `Calls` and `Processes` give it.
/// - **The list.** The process's descriptors are listed, at most `descriptorLimit` of them; the socket descriptors
///   among them are read one at a time, at most `limit` for the look. A list that stopped at its limit, or a look that
///   ran out of sockets to read, gives what was read as stopped at the cap, never as whole.
/// - **Each record** must come back at exactly its size (the live calls check that: a record of another size, or a
///   call that fails, makes the whole process unreadable for the look) and check out: an Internet family whose detail
///   and protocol agree (TCP details for TCP, plain Internet details for UDP and the rest), a TCP state the header
///   names, addresses the system says are of a version the family allows, and sixteen bytes each.
/// - **The state is decided before the version.** A closed TCP socket is neither listener nor connection whatever its
///   addresses say, and says no version (`insi_vflag` 0, seen on every closed socket a review read live: after a
///   refused connect, or a reset), so its own family names its address and no version is checked.
/// - **One socket never makes its process unreadable.** A record that does not check out is passed over and counted
///   (`SocketsRead.unclassified`): the process's other sockets are read as usual. If it stood for a connection already
///   reported, that connection ends at the look, not exactly; if it was the listener that tells a connection's
///   direction, the connection reads outbound. A socket of another family (a local socket) is passed over, and so is a
///   descriptor that was closed, or no longer holds a socket, by the time it was read.
/// - **Addresses** are taken from the bytes the version names: the last four of the sixteen for IPv4, which is how an
///   IPv6 socket that speaks IPv4 gives its addresses (**Verify**), all sixteen for IPv6. A link-local IPv6 address
///   loses the scope the system writes into its third and fourth bytes (**Verify**), so the same address reads the
///   same however it was reached. No address text is parsed or built.
/// - **State.** A TCP socket that listens is a listener; one closed, or open with no remote end, is neither listener
///   nor connection; one in any state from the first attempt on with a remote end is connected. A socket of another
///   protocol is connected when it has a fixed remote end, and otherwise neither.
/// - **This very process.** The sockets read belong to the process only if it still holds its pid once they are read:
///   its key is read again after the last record, and a pid gone or handed to another process makes the reading
///   `gone`. A process's pid does not change while it lives, so one confirmation after the reads covers them all.
///
/// The socket handle (`SocketHandle`) is kept in memory only. Nothing here logs.
package struct SocketRead<Calls: SocketCalls, Processes: ProcessCalls>: Sendable {
    /// The most descriptors of any kind listed for one process: a process holding more reads as stopped at the cap.
    package static var descriptorLimit: Int {
        16384
    }

    let calls: Calls
    let process: ProcessRead<Processes>

    package init(calls: Calls, process: ProcessRead<Processes>) {
        self.calls = calls
        self.process = process
    }

    /// Every Internet socket this very process holds, reading at most `limit` socket records of any family.
    package func sockets(of key: ProcessKey, limit: Int) -> SocketsRead {
        let listed: DescriptorList
        switch calls.socketDescriptors(of: key.pid, limit: Self.descriptorLimit) {
        case let .success(list): listed = list
        case let .failure(failure): return SocketsRead(reading: .failed(failure), socketsRead: 0)
        }
        var readings: [SocketReading] = []
        var spent = 0
        var unclassified = 0
        for descriptor in listed.sockets.prefix(max(0, limit)) {
            spent += 1
            switch calls.socket(of: key.pid, descriptor: descriptor) {
            case let .failure(failure):
                return SocketsRead(reading: .failed(failure), socketsRead: spent, unclassified: unclassified)
            case .success(.closed):
                continue
            case let .success(.socket(record)):
                switch Self.reading(of: record) {
                case let .success(reading?): readings.append(reading)
                case .success(nil): continue
                case .failure: unclassified += 1
                }
            }
        }
        if case let .failure(failure) = process.confirm(key) {
            return SocketsRead(reading: .failed(failure), socketsRead: spent, unclassified: unclassified)
        }
        let isCut = !listed.isComplete || listed.sockets.count > spent
        return SocketsRead(
            reading: isCut ? .stoppedAtCap(readings) : .complete(readings),
            socketsRead: spent,
            unclassified: unclassified
        )
    }

    /// The reading of one socket's record: `nil` for a socket that is not an Internet socket, `notSupported` for a
    /// record that does not check out.
    package static func reading(of record: SocketRecord) -> Result<SocketReading?, ReadFailure> {
        guard record.family != .other else { return .success(nil) }
        guard let (transport, tcpState) = protocols(of: record), tcpState != .unrecognized else {
            return .failure(.notSupported)
        }
        // A closed TCP socket says no version: its family names its address.
        let isClosed = tcpState == .closed
        guard let isIPv4 = isClosed ? record.family == .ipv4 : isIPv4(record),
              let local = address(record.localBytes, isIPv4: isIPv4)
        else { return .failure(.notSupported) }
        let state: SocketState
        if isClosed {
            state = .other
        } else {
            guard let remote = address(record.remoteBytes, isIPv4: isIPv4) else { return .failure(.notSupported) }
            let hasRemote = record.remotePort != 0 && !remote.isWildcard
            if tcpState == .listening {
                state = .listening
            } else {
                state = hasRemote ? .connected(remote: Endpoint(address: remote, port: record.remotePort)) : .other
            }
        }
        return .success(SocketReading(
            handle: SocketHandle(record.handle),
            transport: transport,
            local: Endpoint(address: local, port: record.localPort),
            state: state,
            isDualStack: !isClosed && record.family == .ipv6 && record.saysIPv4 && record.saysIPv6
        ))
    }

    /// The transport a record's detail and protocol agree on, with the TCP state for TCP, or `nil` if they do not
    /// agree: TCP details for TCP, plain Internet details for UDP and the rest.
    static func protocols(of record: SocketRecord) -> (Transport, SocketRecord.TCPState?)? {
        switch (record.detail, record.transport) {
        case let (.tcp(state), .tcp): (.tcp, state)
        case (.internet, .udp): (.udp, nil)
        case (.internet, .other): (.other, nil)
        default: nil
        }
    }

    /// Whether a record's addresses are IPv4, from its family and the versions the system says it uses, or `nil` if
    /// they do not agree. An IPv6 socket that says IPv6 is read as IPv6 even if it says IPv4 too.
    static func isIPv4(_ record: SocketRecord) -> Bool? {
        switch record.family {
        case .ipv4 where record.saysIPv4 && !record.saysIPv6: true
        case .ipv6 where record.saysIPv6: false
        case .ipv6 where record.saysIPv4: true
        default: nil
        }
    }

    /// An address from the system's sixteen bytes, of the version the record names, with a link-local scope cleared.
    static func address(_ bytes: [UInt8], isIPv4: Bool) -> InternetAddress? {
        guard bytes.count == 16 else { return nil }
        guard !isIPv4 else { return InternetAddress(octets: bytes.suffix(4)) }
        var octets = bytes
        if hasEmbeddedScope(octets) {
            octets[2] = 0
            octets[3] = 0
        }
        return InternetAddress(octets: octets)
    }

    /// Whether an IPv6 address is of a kind the system writes its scope into, in the third and fourth bytes:
    /// link-local unicast (`fe80::/10`), and interface-local and link-local multicast (`ff01::/16`, `ff02::/16`).
    static func hasEmbeddedScope(_ octets: [UInt8]) -> Bool {
        let linkLocal = octets[0] == 0xFE && octets[1] & 0xC0 == 0x80
        let multicast = octets[0] == 0xFF && (octets[1] & 0x0F == 0x01 || octets[1] & 0x0F == 0x02)
        return linkLocal || multicast
    }
}
