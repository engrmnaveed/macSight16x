// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `connections` and `listeners`: what `libproc` shows about sockets, for which processes.
enum ConnectionsCommand {
    static func run(_ options: Options) {
        let pids = LibProc.allPIDs()
        var scanner = SocketScanner()
        let start = monotonicSeconds()

        var processesByOwner = Tally<String>()
        var fullInfoFailuresByOwner = Tally<String>()
        var shortInfoOnlyByOwner = Tally<String>()
        var readableByOwner = Tally<String>()
        var listErrorsByOwner = Tally<String>()
        var socketsByOwner = Tally<String>()
        var channelDescriptors = 0
        var processesWithChannels = 0
        var processesWithInternetSockets = 0
        var unixSockets = 0
        var socketInfoFailures = 0
        var sockets: [SocketEntry] = []
        var entries: [pid_t: ProcessEntry] = [:]

        for pid in pids {
            let entry = LibProc.entry(pid)
            entries[pid] = entry
            let owner = entry.owner.rawValue
            processesByOwner.add(owner)
            if entry.fullInfoErrno != 0 {
                fullInfoFailuresByOwner.add("\(owner): \(errnoName(entry.fullInfoErrno))")
            }
            if entry.usedShortInfo { shortInfoOnlyByOwner.add(owner) }

            let result = scanner.scan(pid: pid)
            if result.listErrno == 0 {
                readableByOwner.add(owner)
            } else {
                listErrorsByOwner.add("\(owner): \(errnoName(result.listErrno))")
            }
            unixSockets += result.unixSocketCount
            socketInfoFailures += result.socketInfoFailures
            channelDescriptors += result.channelCount
            if result.channelCount > 0 { processesWithChannels += 1 }
            if !result.sockets.isEmpty { processesWithInternetSockets += 1 }
            socketsByOwner.add(owner, result.sockets.count)
            sockets.append(contentsOf: result.sockets)
        }
        let elapsed = monotonicSeconds() - start

        Out.section("Processes (proc_listallpids, PROC_PIDTBSDINFO)")
        Out.row("processes listed", pids.count)
        for owner in OwnerClass.allCases where processesByOwner[owner.rawValue] > 0 {
            Out.row("  owned by \(owner.rawValue)", processesByOwner[owner.rawValue])
        }
        Out.row("full info refused", fullInfoFailuresByOwner.summary)
        Out.row("short info used instead", shortInfoOnlyByOwner.summary)

        Out.section("Descriptor lists (PROC_PIDLISTFDS)")
        for owner in OwnerClass.allCases where processesByOwner[owner.rawValue] > 0 {
            let readable = readableByOwner[owner.rawValue]
            let total = processesByOwner[owner.rawValue]
            Out.row("  readable, \(owner.rawValue)", "\(readable) of \(total) (\(percent(readable, of: total)))")
        }
        Out.row("refusals", listErrorsByOwner.summary)

        Out.section("Sockets (PROC_PIDFDSOCKETINFO)")
        Out.row("Internet sockets read", sockets.count)
        Out.row("  by owner of the process", socketsByOwner.summary)
        Out.row("processes holding at least one", processesWithInternetSockets)
        Out.row("local (Unix-domain) sockets, not Internet", unixSockets)
        Out.row("sockets that vanished mid-pass", socketInfoFailures)

        var byTransport = Tally<String>()
        var tcpStates = Tally<String>()
        var remoteReach = Tally<String>()
        var connectedTCP = 0
        var connectedUDP = 0
        var unconnectedUDP = 0
        var buffered = 0
        for socket in sockets {
            byTransport.add("\(socket.transportName)\(socket.hasV6 && !socket.hasV4 ? "6" : (socket.hasV4 && socket.hasV6 ? "46" : "4"))")
            if socket.isTCP {
                tcpStates.add(TCPState.name(socket.tcpState ?? -1))
                if socket.isConnected { connectedTCP += 1 }
            } else if socket.isConnected {
                connectedUDP += 1
            } else {
                unconnectedUDP += 1
            }
            if socket.isConnected { remoteReach.add(socket.remote.address.reach.rawValue) }
            if socket.receiveBuffered > 0 || socket.sendBuffered > 0 { buffered += 1 }
        }
        Out.row("by transport and address family", byTransport.summary)
        Out.row("TCP states", tcpStates.summary)
        Out.row("TCP with a remote endpoint", connectedTCP)
        Out.row("UDP with a remote endpoint", connectedUDP)
        Out.row("UDP with no remote endpoint", unconnectedUDP)
        Out.row("remote endpoints by reach", remoteReach.summary)
        Out.row("sockets with bytes waiting in a buffer", buffered)

        Out.section("User-space networking descriptors (channel, nexus)")
        Out.row("descriptors", channelDescriptors)
        Out.row("processes holding at least one", processesWithChannels)
        Out.note("These carry flows that never appear as sockets. libproc gives no endpoints for them.")

        Out.section("Cost of this one pass")
        Out.row("wall time", milliseconds(elapsed))
        Out.row("system calls for descriptors and sockets", scanner.systemCalls)

        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            for socket in sockets.sorted(by: { $0.pid < $1.pid }) {
                let name = sanitized(entries[socket.pid]?.name ?? "?", limit: 32)
                let state = socket.tcpState.map(TCPState.name) ?? "-"
                print("  \(socket.pid) \(name) \(socket.transportName) "
                    + "\(socket.local.address.text):\(socket.local.port) -> "
                    + "\(socket.remote.address.text):\(socket.remote.port) \(state)")
            }
        }
    }

    static func runListeners(_ options: Options) {
        var scanner = SocketScanner()
        var scopes = Tally<String>()
        var owners = Tally<String>()
        var udpScopes = Tally<String>()
        var rows: [String] = []
        for pid in LibProc.allPIDs() {
            let result = scanner.scan(pid: pid)
            guard !result.sockets.isEmpty else { continue }
            let entry = LibProc.entry(pid)
            for socket in result.sockets {
                let scope = bindScope(socket)
                if socket.isListening {
                    scopes.add(scope)
                    owners.add(entry.owner.rawValue)
                    rows.append("  tcp \(socket.local.address.text):\(socket.local.port) \(scope) "
                        + "pid \(pid) \(sanitized(entry.name, limit: 32))")
                } else if !socket.isTCP, socket.local.port != 0, !socket.isConnected {
                    udpScopes.add(scope)
                }
            }
        }
        Out.section("Listening TCP sockets visible through libproc")
        Out.row("total", scopes.total)
        Out.row("by bind scope", scopes.summary)
        Out.row("by owner of the process", owners.summary)
        Out.section("Bound UDP sockets with no fixed peer")
        Out.row("total", udpScopes.total)
        Out.row("by bind scope", udpScopes.summary)
        Out.note("Compare the TCP total with `netstat -anv -p tcp | grep -c LISTEN`, which is system-wide.")
        if options.has("detail") {
            Out.section("Detail (machine-specific; do not paste into public documents)")
            rows.forEach { print($0) }
        }
    }

    /// The bind scope as NET-6 and ACC-3 need it.
    static func bindScope(_ socket: SocketEntry) -> String {
        switch socket.local.address.reach {
        case .loopback: return "this Mac only"
        case .wildcard: return "any device on the network"
        case .linkLocal, .privateRange, .publicInternet: return "one address of this Mac"
        case .multicast: return "multicast"
        }
    }
}
