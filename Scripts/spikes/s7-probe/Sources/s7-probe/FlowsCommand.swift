// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `flows`: real traffic on this Mac. The private statistics framework (undocumented, used here
/// only as the reference) reports each flow as it opens and closes. A `libproc` pass runs once a
/// second beside it. The result is the share of real flows a poller would never have seen.
enum FlowsCommand {
    private struct Tick {
        let start: Double
        let end: Double
        let keys: Set<SocketKey>
    }

    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 300)
        guard let watcher = StatisticsWatcher() else {
            print("private statistics framework not available")
            return
        }
        watcher.refresh()
        watcher.finishInitialLoad()

        var scanner = SocketScanner()
        var ticks: [Tick] = []
        var readable = Set<pid_t>()
        let origin = monotonicSeconds()
        var tick = 0
        while true {
            let due = origin + Double(tick)
            let now = monotonicSeconds()
            if due > now { Thread.sleep(forTimeInterval: due - now) }
            if monotonicSeconds() - origin > seconds { break }
            let start = monotonicSeconds()
            var keys = Set<SocketKey>()
            for pid in LibProc.allPIDs() {
                let result = scanner.scan(pid: pid)
                if result.listErrno == 0 { readable.insert(pid) }
                for socket in result.sockets { keys.insert(socket.key) }
            }
            ticks.append(Tick(start: start, end: monotonicSeconds(), keys: keys))
            tick += 1
        }
        let finishedAt = monotonicSeconds()
        watcher.refresh()
        let own = getpid()
        let all = watcher.snapshot().filter { $0.pid != own }
        let fresh = all.filter { !$0.existedAtStart }

        Out.section("Real traffic, \(Int(seconds)) s: framework events against libproc passes one second apart")
        Out.row("passes", ticks.count)
        Out.row("flows open when the run began", all.count - fresh.count)
        Out.row("flows that began during the run", fresh.count)
        Out.row("  never described (gone too soon)", fresh.filter { !$0.described }.count)

        var providers = Tally<String>()
        fresh.forEach { providers.add($0.provider.isEmpty ? "(not described)" : $0.provider) }
        Out.row("  by provider", providers.summary)

        report(
            title: "TCP connections with a remote endpoint",
            flows: fresh.filter { $0.described && $0.isTCP && $0.hasRemote },
            ticks: ticks, finishedAt: finishedAt
        )
        report(
            title: "  of which to another machine",
            flows: fresh.filter { $0.described && $0.isTCP && $0.hasRemote && $0.remote?.address.isLoopback == false },
            ticks: ticks, finishedAt: finishedAt
        )
        report(
            title: "  of which to this Mac (loopback)",
            flows: fresh.filter { $0.described && $0.isTCP && $0.hasRemote && $0.remote?.address.isLoopback == true },
            ticks: ticks, finishedAt: finishedAt
        )
        report(
            title: "UDP flows with a remote endpoint",
            flows: fresh.filter { $0.described && !$0.isTCP && $0.hasRemote },
            ticks: ticks, finishedAt: finishedAt
        )
        let other = fresh.filter { $0.described && !$0.hasRemote }
        Out.section("Flows that never showed a remote endpoint")
        Out.row("TCP (closed before connecting, or too brief to ask again)", other.filter(\.isTCP).count)
        Out.row("  of those, gone within 0.1 s", other.filter {
            $0.isTCP && (($0.removedAt ?? finishedAt) - $0.addedAt) < 0.1
        }.count)
        Out.row("  of those, carried any bytes", other.filter { $0.isTCP && ($0.receivedBytes + $0.sentBytes) > 0 }.count)
        Out.row("UDP (unconnected sockets)", other.filter { !$0.isTCP }.count)
    }

    private static func report(title: String, flows: [StatisticsFlow], ticks: [Tick], finishedAt: Double) {
        Out.section(title)
        Out.row("count", flows.count)
        guard !flows.isEmpty else { return }

        let edges: [(label: String, upper: Double)] = [
            ("under 0.1 s", 0.1), ("0.1 to 0.5 s", 0.5), ("0.5 to 1 s", 1), ("1 to 5 s", 5),
            ("5 to 30 s", 30), ("30 s or more", .infinity),
        ]
        var bucketCount = [Int](repeating: 0, count: edges.count)
        var bucketMissOne = [Int](repeating: 0, count: edges.count)
        var bucketMissFive = [Double](repeating: 0, count: edges.count)
        var missOne = 0
        var missFive = 0.0
        var bytesAll: UInt64 = 0
        var bytesMissedOne: UInt64 = 0
        var bytesMissedFive = 0.0
        var stillOpen = 0

        for flow in flows {
            let end = flow.removedAt ?? finishedAt
            if flow.removedAt == nil { stillOpen += 1 }
            let lifetime = end - flow.addedAt
            let bucket = edges.firstIndex { lifetime < $0.upper } ?? edges.count - 1
            bucketCount[bucket] += 1
            var hits: [Int] = []
            if let pid = flow.pid, let local = flow.local {
                let key = SocketKey(pid: pid, isTCP: flow.isTCP, localPort: local.port)
                hits = ticks.indices.filter { index in
                    ticks[index].keys.contains(key)
                        && ticks[index].end >= flow.addedAt - 0.05
                        && ticks[index].start <= end + 0.05
                }
            }
            let bytes = flow.receivedBytes + flow.sentBytes
            bytesAll += bytes
            if hits.isEmpty {
                missOne += 1
                bucketMissOne[bucket] += 1
                bytesMissedOne += bytes
            }
            let seenShare = Double(Set(hits.map { $0 % 5 }).count) / 5
            missFive += 1 - seenShare
            bucketMissFive[bucket] += 1 - seenShare
            bytesMissedFive += Double(bytes) * (1 - seenShare)
        }

        Out.row("still open at the end", stillOpen)
        Out.row("missed by a 1 s poll", "\(missOne) (\(percent(missOne, of: flows.count)))")
        Out.row("missed by a 5 s poll", String(format: "%.0f (%.1f%%)", missFive, 100 * missFive / Double(flows.count)))
        if bytesAll > 0 {
            Out.row("bytes carried by all of them", bytesAll)
            Out.row("  share of bytes on flows missed at 1 s", percent(Double(bytesMissedOne) / Double(bytesAll)))
            Out.row("  share of bytes on flows missed at 5 s", percent(bytesMissedFive / Double(bytesAll)))
        }
        print("")
        print("  lifetime        count   share   missed at 1 s   missed at 5 s")
        for (index, edge) in edges.enumerated() where bucketCount[index] > 0 {
            let count = Double(bucketCount[index])
            let label = edge.label.padding(toLength: 14, withPad: " ", startingAt: 0)
            print(String(
                format: "  %@ %6d  %5.1f%%   %12.1f%%   %12.1f%%",
                label, bucketCount[index], 100 * count / Double(flows.count),
                100 * Double(bucketMissOne[index]) / count, 100 * bucketMissFive[index] / count
            ))
        }
    }
}
