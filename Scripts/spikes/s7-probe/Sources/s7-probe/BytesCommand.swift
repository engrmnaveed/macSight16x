// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `bytes`: where byte counts can come from, documented and not.
enum BytesCommand {
    static func run(_ options: Options) {
        documentedPerSocket()
        documentedPerInterface()
        undocumentedStatistics(options)
    }

    /// Sends a known amount through a loopback connection inside this process, then looks at
    /// what `libproc` reports for the two sockets.
    private static func documentedPerSocket() {
        Out.section("Documented, per socket: libproc after a 1 MiB loopback transfer")
        guard let pair = LoopbackPair() else {
            Out.note("could not create a loopback connection")
            return
        }
        defer { pair.close() }
        let amount = 1 << 20
        let moved = pair.transfer(bytes: amount)
        var scanner = SocketScanner()
        let own = scanner.scan(pid: getpid())
        let ours = own.sockets.filter { $0.local.port == pair.clientPort || $0.remote.port == pair.clientPort }
        Out.row("bytes sent and read back", moved)
        Out.row("sockets found for the transfer", ours.count)
        for socket in ours {
            Out.row("  bytes waiting (receive, send)", "\(socket.receiveBuffered), \(socket.sendBuffered)")
        }
        Out.note("socket_info has buffer occupancy only. It has no running total of bytes sent or received.")
        Out.note("rusage_info_v6 (proc_pid_rusage) has disk and energy totals per process, and no network field.")
    }

    /// Interface totals from the routing sysctl (`NET_RT_IFLIST2`, `if_msghdr2`, `if_data64`).
    private static func documentedPerInterface() {
        Out.section("Documented, per interface: sysctl NET_RT_IFLIST2 (64-bit counters)")
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            Out.note("sysctl failed: \(errnoName(errno))")
            return
        }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else {
            Out.note("sysctl failed: \(errnoName(errno))")
            return
        }
        var interfaces = 0
        var active = 0
        var offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let detail = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    interfaces += 1
                    if detail.ifm_data.ifi_ibytes > 0 || detail.ifm_data.ifi_obytes > 0 { active += 1 }
                }
                guard header.ifm_msglen > 0 else { break }
                offset += Int(header.ifm_msglen)
            }
        }
        Out.row("interfaces listed", interfaces)
        Out.row("interfaces with traffic counted", active)
        Out.note("Totals for the whole Mac per interface. Nothing per process or per connection.")
    }

    /// What the private framework adds. Undocumented; measured only.
    private static func undocumentedStatistics(_ options: Options) {
        Out.section("UNDOCUMENTED, per flow: private NetworkStatistics framework")
        guard let watcher = StatisticsWatcher() else {
            Out.note("framework or symbols not available")
            return
        }
        // A known transfer, to check the counters against.
        let pair = LoopbackPair()
        let amount = 1 << 20
        let moved = pair?.transfer(bytes: amount) ?? 0
        watcher.refresh()
        Thread.sleep(forTimeInterval: 0.5)
        watcher.refresh()
        let flows = watcher.snapshot()
        let keys = watcher.reportedKeys()

        Out.row("flows reported", flows.count)
        Out.row("  with a description", flows.filter(\.described).count)
        Out.row("  with byte counts", flows.filter(\.countsSeen).count)
        Out.row("  with non-zero byte counts", flows.filter { $0.receivedBytes > 0 || $0.sentBytes > 0 }.count)

        var providers = Tally<String>()
        var owners = Tally<String>()
        var pidOwners: [pid_t: OwnerClass] = [:]
        for flow in flows {
            providers.add(flow.provider.isEmpty ? "(none)" : flow.provider)
            guard let pid = flow.pid else {
                owners.add("no pid")
                continue
            }
            let owner = pidOwners[pid] ?? LibProc.entry(pid).owner
            pidOwners[pid] = owner
            owners.add(owner.rawValue)
        }
        Out.row("by provider", providers.summary)
        Out.row("by owner of the process", owners.summary)
        Out.row("description fields", keys.description.joined(separator: ", "))
        Out.row("count fields", keys.counts.joined(separator: ", "))

        if let pair {
            let ownPID = getpid()
            let port = pair.clientPort
            var own: [StatisticsFlow] = []
            for flow in flows where flow.pid == ownPID {
                let localPort = flow.local?.port ?? 0
                let remotePort = flow.remote?.port ?? 0
                if localPort == port || remotePort == port { own.append(flow) }
            }
            Out.row("check: bytes moved in our own transfer", moved)
            for flow in own {
                Out.row("  framework says (received, sent)", "\(flow.receivedBytes), \(flow.sentBytes)")
            }
            pair.close()
        }

        compareWithLibProc(flows, pidOwners: pidOwners)

        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            for flow in flows {
                let name = flow.pid.map { sanitized(LibProc.entry($0).name, limit: 32) } ?? "?"
                print("  \(flow.pid ?? -1) \(name) \(flow.provider) \(flow.tcpState) "
                    + "\(flow.local?.address.text ?? "?"):\(flow.local?.port ?? 0) -> "
                    + "\(flow.remote?.address.text ?? "?"):\(flow.remote?.port ?? 0) "
                    + "rx \(flow.receivedBytes) tx \(flow.sentBytes)")
            }
        }
    }

    /// Which flows the framework reports that a `libproc` pass taken at the same moment does not.
    private static func compareWithLibProc(_ flows: [StatisticsFlow], pidOwners: [pid_t: OwnerClass]) {
        var scanner = SocketScanner()
        var keys = Set<SocketKey>()
        var readable = Set<pid_t>()
        for result in scanner.scanAll().processes {
            if result.listErrno == 0 { readable.insert(result.pid) }
            for socket in result.sockets { keys.insert(socket.key) }
        }
        var matched = 0
        var reasons = Tally<String>()
        let open = flows.filter { $0.removedAt == nil && $0.described }
        for flow in open {
            guard let pid = flow.pid, let local = flow.local else {
                reasons.add("no pid or local endpoint in the description")
                continue
            }
            if keys.contains(SocketKey(pid: pid, isTCP: flow.isTCP, localPort: local.port)) {
                matched += 1
            } else if !readable.contains(pid) {
                reasons.add("process not readable (\((pidOwners[pid] ?? .unknown).rawValue))")
            } else if flow.isUserSpace {
                reasons.add("user-space flow, no socket (\(flow.provider))")
            } else {
                reasons.add("readable process, kernel flow, no matching socket (\(flow.provider))")
            }
        }
        Out.section("Same moment: framework flows against a libproc pass")
        Out.row("open flows described by the framework", open.count)
        Out.row("also visible through libproc", "\(matched) (\(percent(matched, of: open.count)))")
        Out.row("not visible through libproc, by reason", reasons.summary)
    }
}

/// A TCP connection from this process to itself over 127.0.0.1.
final class LoopbackPair {
    private let listener: Int32
    private let client: Int32
    private let server: Int32
    let clientPort: UInt16
    let listenerPort: UInt16

    init?() {
        let listening = socket(AF_INET, SOCK_STREAM, 0)
        guard listening >= 0 else { return nil }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listening, $0, size) }
        }
        guard bound == 0, listen(listening, 16) == 0 else {
            Darwin.close(listening)
            return nil
        }
        let port = Self.localPort(of: listening)
        address.sin_port = port.bigEndian
        let connecting = socket(AF_INET, SOCK_STREAM, 0)
        guard connecting >= 0 else {
            Darwin.close(listening)
            return nil
        }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(connecting, $0, size) }
        }
        let accepted = connected == 0 ? accept(listening, nil, nil) : -1
        guard accepted >= 0 else {
            Darwin.close(listening)
            Darwin.close(connecting)
            return nil
        }
        listener = listening
        client = connecting
        server = accepted
        listenerPort = port
        clientPort = Self.localPort(of: connecting)
    }

    static func localPort(of descriptor: Int32) -> UInt16 {
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let status = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &length)
            }
        }
        return status == 0 ? UInt16(bigEndian: address.sin_port) : 0
    }

    /// Writes `bytes` from the client side and reads them on the server side. Returns the amount read.
    func transfer(bytes: Int) -> Int {
        let chunk = [UInt8](repeating: 0x5A, count: 16384)
        var scratch = [UInt8](repeating: 0, count: 16384)
        let capacity = scratch.count
        var read = 0
        var written = 0
        while written < bytes {
            let wanted = min(chunk.count, bytes - written)
            let sent = chunk.withUnsafeBytes { send(client, $0.baseAddress, wanted, 0) }
            guard sent > 0 else { break }
            written += sent
            var pending = sent
            while pending > 0 {
                let room = min(capacity, pending)
                let got = scratch.withUnsafeMutableBytes { recv(server, $0.baseAddress, room, 0) }
                guard got > 0 else { return read }
                read += got
                pending -= got
            }
        }
        return read
    }

    func close() {
        Darwin.close(client)
        Darwin.close(server)
        Darwin.close(listener)
    }
}
