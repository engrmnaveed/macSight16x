// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// Socket calls read from a script: each pid's descriptor list, and what each descriptor holds. Every value is made
/// up; addresses come from the ranges reserved for documentation.
final class ScriptedSocketCalls: SocketCalls {
    struct Script {
        var lists: [Int32: Result<DescriptorList, ReadFailure>] = [:]
        var sockets: [Int32: [Int32: Result<SocketLookup, ReadFailure>]] = [:]
    }

    private struct State {
        var script: Script
        var reads = 0
        var limits: [Int] = []
    }

    private let state: Mutex<State>

    init(_ script: Script) {
        state = Mutex(State(script: script))
    }

    /// How many socket records were asked for.
    var reads: Int {
        state.withLock(\.reads)
    }

    /// The descriptor limits the lists were asked with.
    var limits: [Int] {
        state.withLock(\.limits)
    }

    func socketDescriptors(of pid: Int32, limit: Int) -> Result<DescriptorList, ReadFailure> {
        state.withLock { state in
            state.limits.append(limit)
            return state.script.lists[pid] ?? .failure(.gone)
        }
    }

    func socket(of pid: Int32, descriptor: Int32) -> Result<SocketLookup, ReadFailure> {
        state.withLock { state in
            state.reads += 1
            return state.script.sockets[pid]?[descriptor] ?? .success(.closed)
        }
    }
}

/// Made-up socket records.
enum Sockets {
    /// Sixteen bytes holding an IPv4 address, as the system gives one.
    static func v4(_ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8) -> [UInt8] {
        [UInt8](repeating: 0, count: 12) + [first, second, third, fourth]
    }

    /// Sixteen bytes of an IPv6 address in 2001:db8::/32, ending in `last`.
    static func v6(_ last: UInt8, prefix: [UInt8] = [0x20, 0x01, 0x0D, 0xB8]) -> [UInt8] {
        prefix + [UInt8](repeating: 0, count: 11 - prefix.count + 4) + [last]
    }

    static let none = [UInt8](repeating: 0, count: 16)

    static func tcp(
        _ handle: UInt64,
        state: SocketRecord.TCPState = .open,
        local: [UInt8] = v4(192, 0, 2, 7),
        localPort: UInt16 = 50000,
        remote: [UInt8] = v4(203, 0, 113, 10),
        remotePort: UInt16 = 443,
        family: SocketRecord.Family = .ipv4,
        saysIPv4: Bool = true,
        saysIPv6: Bool = false
    ) -> SocketRecord {
        SocketRecord(
            family: family,
            detail: .tcp(state),
            transport: .tcp,
            saysIPv4: saysIPv4,
            saysIPv6: saysIPv6,
            localBytes: local,
            remoteBytes: remote,
            localPort: localPort,
            remotePort: remotePort,
            handle: handle
        )
    }

    static func udp(_ handle: UInt64, remote: [UInt8] = none, remotePort: UInt16 = 0) -> SocketRecord {
        SocketRecord(
            family: .ipv4,
            detail: .internet,
            transport: .udp,
            saysIPv4: true,
            saysIPv6: false,
            localBytes: v4(192, 0, 2, 7),
            remoteBytes: remote,
            localPort: 5353,
            remotePort: remotePort,
            handle: handle
        )
    }

    static func local(_ handle: UInt64) -> SocketRecord {
        SocketRecord(
            family: .other,
            detail: .other,
            transport: .other,
            saysIPv4: false,
            saysIPv6: false,
            localBytes: [],
            remoteBytes: [],
            localPort: 0,
            remotePort: 0,
            handle: handle
        )
    }
}

/// The rules that make one reading of a process's sockets from the system's calls, on scripted calls.
struct SocketReadTests {
    static let tool = Fixture.key(40, started: 3)

    static func read(
        _ sockets: ScriptedSocketCalls.Script,
        processes: ScriptedProcessCalls.Script = Kernel.script(tool)
    ) -> (SocketRead<ScriptedSocketCalls, ScriptedProcessCalls>, ScriptedSocketCalls) {
        let calls = ScriptedSocketCalls(sockets)
        let process = ProcessRead(calls: ScriptedProcessCalls(processes), personUserID: Fixture.person)
        return (SocketRead(calls: calls, process: process), calls)
    }

    static func script(_ lookups: [Int32: Result<SocketLookup, ReadFailure>], complete: Bool = true)
        -> ScriptedSocketCalls.Script
    {
        var script = ScriptedSocketCalls.Script()
        script.lists[tool.pid] = .success(DescriptorList(sockets: lookups.keys.sorted(), isComplete: complete))
        script.sockets[tool.pid] = lookups
        return script
    }

    static func reading(_ record: SocketRecord) -> Result<SocketReading?, ReadFailure> {
        SocketRead<ScriptedSocketCalls, ScriptedProcessCalls>.reading(of: record)
    }

    @Test func `a process's Internet sockets, read whole; other families and closed descriptors are passed over`() {
        let (read, calls) = Self.read(Self.script([
            3: .success(.socket(Sockets.tcp(1))),
            4: .success(.socket(Sockets.tcp(
                2,
                state: .listening,
                local: Sockets.none,
                localPort: 8080,
                remote: Sockets.none,
                remotePort: 0
            ))),
            5: .success(.socket(Sockets.udp(3, remote: Sockets.v4(198, 51, 100, 1), remotePort: 53))),
            6: .success(.socket(Sockets.udp(4))),
            7: .success(.socket(Sockets.local(5))),
            8: .success(.closed),
        ]))
        let read2 = read.sockets(of: Self.tool, limit: 100)
        #expect(read2.socketsRead == 6)
        #expect(calls.limits == [SocketRead<ScriptedSocketCalls, ScriptedProcessCalls>.descriptorLimit])
        #expect(read2.reading == .complete([
            SocketReading(
                handle: SocketHandle(1),
                transport: .tcp,
                local: Endpoint(address: .ipv4(192, 0, 2, 7), port: 50000),
                state: .connected(remote: Endpoint(address: .ipv4(203, 0, 113, 10), port: 443))
            ),
            SocketReading(
                handle: SocketHandle(2),
                transport: .tcp,
                local: Endpoint(address: .ipv4(0, 0, 0, 0), port: 8080),
                state: .listening
            ),
            SocketReading(
                handle: SocketHandle(3),
                transport: .udp,
                local: Endpoint(address: .ipv4(192, 0, 2, 7), port: 5353),
                state: .connected(remote: Endpoint(address: .ipv4(198, 51, 100, 1), port: 53))
            ),
            SocketReading(
                handle: SocketHandle(4),
                transport: .udp,
                local: Endpoint(address: .ipv4(192, 0, 2, 7), port: 5353),
                state: .other
            ),
        ]))
    }

    @Test func `a list cut at its limit, or a look out of sockets to read, is stopped at the cap, never whole`() {
        var lookups: [Int32: Result<SocketLookup, ReadFailure>] = [:]
        for descriptor in Int32(3) ... 7 {
            lookups[descriptor] = .success(.socket(Sockets.tcp(UInt64(descriptor), localPort: UInt16(descriptor))))
        }
        let (cut, _) = Self.read(Self.script(lookups, complete: false))
        guard case let .stoppedAtCap(all) = cut.sockets(of: Self.tool, limit: 100).reading else {
            Issue.record("A cut list read as whole")
            return
        }
        #expect(all.count == 5)
        let (limited, calls) = Self.read(Self.script(lookups))
        let read = limited.sockets(of: Self.tool, limit: 2)
        #expect(read.socketsRead == 2)
        #expect(calls.reads == 2)
        guard case let .stoppedAtCap(some) = read.reading else {
            Issue.record("A look out of sockets read a process as whole")
            return
        }
        #expect(some.map(\.handle) == [SocketHandle(3), SocketHandle(4)])
        // Exactly as many sockets as the limit is whole.
        #expect(limited.sockets(of: Self.tool, limit: 5).reading == .complete(all))
    }

    @Test func `a failure of the list or of any one socket is the whole process's`() {
        for failure in ReadFailure.allCases {
            var script = Self.script([:])
            script.lists[Self.tool.pid] = .failure(failure)
            #expect(Self.read(script).0.sockets(of: Self.tool, limit: 10).reading == .failed(failure))
            let (read, _) = Self.read(Self.script([3: .success(.socket(Sockets.tcp(1))), 4: .failure(failure)]))
            #expect(read.sockets(of: Self.tool, limit: 10) == SocketsRead(reading: .failed(failure), socketsRead: 2))
        }
    }

    @Test func `sockets read for a pid that went to another process, or whose process exited, are gone`() {
        let lookups: [Int32: Result<SocketLookup, ReadFailure>] = [3: .success(.socket(Sockets.tcp(1)))]
        var reused = Kernel.script(Self.tool)
        reused.records[Self.tool.pid] = [Kernel.record(Fixture.key(40, started: 9))]
        #expect(Self.read(Self.script(lookups), processes: reused).0.sockets(of: Self.tool, limit: 10).reading
            == .failed(.gone))
        var exited = Kernel.script(Self.tool)
        exited.records[Self.tool.pid] = [Kernel.record(Self.tool, exited: true)]
        #expect(Self.read(Self.script(lookups), processes: exited).0.sockets(of: Self.tool, limit: 10).reading
            == .failed(.gone))
    }

    @Test func `a record that does not check out is passed over and counted; the process stays readable`() {
        var wrongVersion = Sockets.tcp(1)
        wrongVersion.saysIPv6 = true
        var noVersion = Sockets.tcp(1, family: .ipv6, saysIPv4: false)
        noVersion.saysIPv6 = false
        var udpAsTCP = Sockets.tcp(1)
        udpAsTCP.transport = .udp
        var tcpAsInternet = Sockets.tcp(1)
        tcpAsInternet.detail = .internet
        var short = Sockets.tcp(1)
        short.remoteBytes = [203, 0, 113, 10]
        var noDetail = Sockets.tcp(1)
        noDetail.detail = .other
        let strangeState = Sockets.tcp(1, state: .unrecognized)
        let other = Sockets.tcp(2, localPort: 50001, remote: Sockets.v4(203, 0, 113, 11))
        let otherReading = SocketReading(
            handle: SocketHandle(2),
            transport: .tcp,
            local: Endpoint(address: .ipv4(192, 0, 2, 7), port: 50001),
            state: .connected(remote: Endpoint(address: .ipv4(203, 0, 113, 11), port: 443))
        )
        for record in [wrongVersion, noVersion, udpAsTCP, tcpAsInternet, short, noDetail, strangeState] {
            #expect(Self.reading(record) == .failure(.notSupported))
            let (read, _) = Self.read(Self.script([3: .success(.socket(record)), 4: .success(.socket(other))]))
            let sockets = read.sockets(of: Self.tool, limit: 10)
            #expect(sockets.reading == .complete([otherReading]))
            #expect(sockets.socketsRead == 2)
            #expect(sockets.unclassified == 1)
        }
    }

    /// A TCP socket in the closed state as a review read it live: after a refused loopback connect, or a reset, the
    /// record says neither version (`insi_vflag` 0).
    static func closed(_ handle: UInt64, family: SocketRecord.Family) -> SocketRecord {
        Sockets.tcp(
            handle,
            state: .closed,
            local: Sockets.none,
            localPort: 0,
            remote: Sockets.none,
            remotePort: 0,
            family: family,
            saysIPv4: false,
            saysIPv6: false
        )
    }

    @Test func `a closed TCP socket is neither listener nor connection, whatever version it says, and no failure`() {
        for family in [SocketRecord.Family.ipv4, .ipv6] {
            let record = Self.closed(1, family: family)
            #expect((try? Self.reading(record).get())??.state == .other)
            var addressed = record
            addressed.saysIPv4 = true
            addressed.saysIPv6 = true
            addressed.remoteBytes = Sockets.v4(203, 0, 113, 10)
            addressed.remotePort = 443
            #expect((try? Self.reading(addressed).get())??.state == .other)
            let open = Sockets.tcp(2)
            let (read, _) = Self.read(Self.script([3: .success(.socket(record)), 4: .success(.socket(open))]))
            let sockets = read.sockets(of: Self.tool, limit: 10)
            guard case let .complete(list) = sockets.reading else {
                Issue.record("A closed socket made its process unreadable")
                continue
            }
            #expect(list.map(\.state) == [
                .other,
                .connected(remote: Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)),
            ])
            #expect(sockets.unclassified == 0)
        }
    }

    @Test func `an IPv6 socket that speaks IPv4 gives IPv4 addresses; one that says both reads as IPv6`() throws {
        let mapped = Sockets.tcp(1, family: .ipv6, saysIPv4: true, saysIPv6: false)
        let reading = try #require(try Self.reading(mapped).get())
        #expect(reading.local == Endpoint(address: .ipv4(192, 0, 2, 7), port: 50000))
        #expect(reading.state == .connected(remote: Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)))
        let both = Sockets.tcp(2, local: Sockets.v6(7), remote: Sockets.v6(10), family: .ipv6, saysIPv6: true)
        let six = try #require(try Self.reading(both).get())
        #expect(six.local.address == InternetAddress(octets: Sockets.v6(7)))
        #expect(try six.state == .connected(remote: Endpoint(
            address: #require(InternetAddress(octets: Sockets.v6(10))),
            port: 443
        )))
    }

    @Test func `a link-local address loses the scope written into it, and no other address changes`() throws {
        let scoped: [UInt8] = [0xFE, 0x80, 0x00, 0x04] + [UInt8](repeating: 0, count: 11) + [1]
        let multicast: [UInt8] = [0xFF, 0x02, 0x00, 0x04] + [UInt8](repeating: 0, count: 11) + [1]
        let global: [UInt8] = [0x20, 0x01, 0x0D, 0xB8, 0x00, 0x04] + [UInt8](repeating: 0, count: 9) + [1]
        let record = Sockets.tcp(1, local: scoped, remote: multicast, family: .ipv6, saysIPv4: false, saysIPv6: true)
        let reading = try #require(try Self.reading(record).get())
        #expect(reading.local.address.octets == [0xFE, 0x80, 0, 0] + [UInt8](repeating: 0, count: 11) + [1])
        guard case let .connected(remote) = reading.state else {
            Issue.record("A socket with a remote end read as not connected")
            return
        }
        #expect(remote.address.octets == [0xFF, 0x02, 0, 0] + [UInt8](repeating: 0, count: 11) + [1])
        let plain = Sockets.tcp(2, local: global, remote: global, family: .ipv6, saysIPv4: false, saysIPv6: true)
        #expect(try Self.reading(plain).get()?.local.address.octets == global)
    }

    @Test func `TCP states: listening, closed, open with and without a remote end; UDP by its remote end`() {
        func state(_ record: SocketRecord) -> SocketState? {
            try? Self.reading(record).get()?.state
        }
        let remote = Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)
        #expect(state(Sockets.tcp(1, state: .listening)) == .listening)
        #expect(state(Sockets.tcp(1, state: .closed)) == .other)
        #expect(state(Sockets.tcp(1, state: .open)) == .connected(remote: remote))
        #expect(state(Sockets.tcp(1, state: .open, remotePort: 0)) == .other)
        #expect(state(Sockets.tcp(1, state: .open, remote: Sockets.none)) == .other)
        #expect(state(Sockets.udp(1)) == .other)
        #expect(state(Sockets.udp(1, remote: Sockets.v4(198, 51, 100, 1), remotePort: 0)) == .other)
        var raw = Sockets.udp(1, remote: Sockets.v4(198, 51, 100, 1), remotePort: 7)
        raw.transport = .other
        #expect((try? Self.reading(raw).get())??.transport == .other)
        #expect(Self.reading(Sockets.local(1)) == .success(nil))
    }
}
