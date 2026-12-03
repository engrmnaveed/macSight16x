// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `gaps`: a controlled load against a listener this process starts on 127.0.0.1, to measure
/// the share of short-lived connections that polling with `libproc` never sees.
enum GapsCommand {
    static let lifetimes: [Double] = [0.05, 0.1, 0.25, 0.5, 1, 2, 3, 5, 10]

    static func run(_ options: Options) {
        let seconds = options.double("seconds", default: 120)
        let perBucket = options.int("per-bucket", default: 200)
        guard let load = LoadGenerator() else {
            print("could not start a local listener")
            return
        }
        let origin = monotonicSeconds()
        load.schedule(lifetimes: lifetimes, perBucket: perBucket, origin: origin, window: seconds)

        // Poll once a second. Each pass covers every process, as the product would.
        var scanner = SocketScanner()
        var ticks: [(start: Double, end: Double, ports: Set<UInt16>)] = []
        let own = getpid()
        var tick = 0
        while true {
            let due = origin + Double(tick)
            let now = monotonicSeconds()
            if due > now { Thread.sleep(forTimeInterval: due - now) }
            if monotonicSeconds() - origin > seconds + 1 { break }
            let start = monotonicSeconds()
            var ports = Set<UInt16>()
            for pid in LibProc.allPIDs() {
                let result = scanner.scan(pid: pid)
                guard pid == own else { continue }
                for socket in result.sockets
                    where socket.remote.port == load.listenerPort && socket.remote.address.isLoopback {
                    ports.insert(socket.local.port)
                }
            }
            ticks.append((start, monotonicSeconds(), ports))
            tick += 1
        }
        Thread.sleep(forTimeInterval: 0.3)
        let connections = load.finish()

        Out.section("Controlled load: connections to a local listener, polled with libproc")
        Out.row("window", "\(Int(seconds)) s, \(ticks.count) passes one second apart")
        Out.row("mean pass time", milliseconds(ticks.map { $0.end - $0.start }.mean))
        Out.row("connections opened and closed", connections.filter { $0.closedAt != nil }.count)
        Out.row("connections that failed to open", load.failures)
        print("")
        print("  lifetime   count   missed at 1 s   expected   missed at 5 s   expected")
        for (bucket, lifetime) in lifetimes.enumerated() {
            let group = connections.filter { $0.bucket == bucket && $0.closedAt != nil }
            guard !group.isEmpty else { continue }
            var seenAtOne = 0
            var seenAtFive = 0.0
            for connection in group {
                let hits = ticks.indices.filter { index in
                    ticks[index].ports.contains(connection.localPort)
                        && ticks[index].end >= connection.openedAt
                        && ticks[index].start <= (connection.closedAt ?? connection.openedAt)
                }
                if !hits.isEmpty { seenAtOne += 1 }
                // A five-second poller is every fifth pass. Average over its five possible phases.
                let phases = Set(hits.map { $0 % 5 })
                seenAtFive += Double(phases.count) / 5
            }
            let count = Double(group.count)
            let missOne = 1 - Double(seenAtOne) / count
            let missFive = 1 - seenAtFive / count
            let line = String(
                format: "  %6.2f s   %5d   %12.1f%%   %7.1f%%   %12.1f%%   %7.1f%%",
                lifetime, group.count,
                100 * missOne, 100 * max(0, 1 - lifetime / 1),
                100 * missFive, 100 * max(0, 1 - lifetime / 5)
            )
            print(line)
        }
        Out.note("Expected: a connection that lives L seconds is seen by a poll every T seconds")
        Out.note("with probability min(1, L / T) when its start is random.")
    }
}

/// Opens and closes TCP connections to its own listener on 127.0.0.1 on a schedule.
///
/// `@unchecked Sendable`: the schedule runs on one serial queue and the accept side on another;
/// the records they share are only touched while holding `lock`.
final class LoadGenerator: @unchecked Sendable {
    struct Connection: Sendable {
        let bucket: Int
        var localPort: UInt16
        var openedAt: Double
        var closedAt: Double?
    }

    let listenerPort: UInt16
    private let listener: Int32
    private let clients = DispatchQueue(label: "s7-probe.load.clients")
    private let servers = DispatchQueue(label: "s7-probe.load.servers")
    private let lock = NSLock()
    private var records: [Connection] = []
    private var failureCount = 0
    private var acceptSource: DispatchSourceRead?
    private var serverSources: [Int32: DispatchSourceRead] = [:]

    var failures: Int {
        lock.lock()
        defer { lock.unlock() }
        return failureCount
    }

    init?() {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var address = Self.loopbackAddress(port: 0)
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        guard bound == 0, listen(descriptor, 1024) == 0 else {
            close(descriptor)
            return nil
        }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        listener = descriptor
        listenerPort = LoopbackPair.localPort(of: descriptor)

        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: servers)
        source.setEventHandler { [weak self] in self?.acceptPending() }
        source.resume()
        acceptSource = source
    }

    private static func loopbackAddress(port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = port.bigEndian
        return address
    }

    /// Runs on `servers`. Accepts what is waiting and closes each accepted socket when its peer closes.
    private func acceptPending() {
        while true {
            let accepted = accept(listener, nil, nil)
            guard accepted >= 0 else { return }
            let source = DispatchSource.makeReadSource(fileDescriptor: accepted, queue: servers)
            source.setEventHandler { [weak self] in
                var scratch = [UInt8](repeating: 0, count: 256)
                let got = recv(accepted, &scratch, scratch.count, 0)
                if got <= 0 { self?.serverSources.removeValue(forKey: accepted)?.cancel() }
            }
            source.setCancelHandler { close(accepted) }
            serverSources[accepted] = source
            source.resume()
        }
    }

    /// Plans `perBucket` connections for each lifetime, each starting at a random moment in the window.
    func schedule(lifetimes: [Double], perBucket: Int, origin: Double, window: Double) {
        var generator = SystemRandomNumberGenerator()
        for (bucket, lifetime) in lifetimes.enumerated() {
            let latestStart = max(1.5, window - lifetime - 0.5)
            for _ in 0..<perBucket {
                let offset = Double.random(in: 1.0..<latestStart, using: &generator)
                let delay = max(0, origin + offset - monotonicSeconds())
                clients.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.open(bucket: bucket, lifetime: lifetime)
                }
            }
        }
    }

    /// Runs on `clients`.
    private func open(bucket: Int, lifetime: Double) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = Self.loopbackAddress(port: listenerPort)
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let connected = descriptor < 0 ? -1 : withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, size) }
        }
        guard connected == 0 else {
            if descriptor >= 0 { close(descriptor) }
            lock.lock()
            failureCount += 1
            lock.unlock()
            return
        }
        let record = Connection(
            bucket: bucket,
            localPort: LoopbackPair.localPort(of: descriptor),
            openedAt: monotonicSeconds()
        )
        lock.lock()
        let index = records.count
        records.append(record)
        lock.unlock()
        clients.asyncAfter(deadline: .now() + lifetime) { [weak self] in
            guard let self else { return }
            // Timestamp first: the socket leaves the descriptor table at close().
            let closedAt = monotonicSeconds()
            close(descriptor)
            self.lock.lock()
            self.records[index].closedAt = closedAt
            self.lock.unlock()
        }
    }

    /// Stops accepting and returns what was recorded.
    func finish() -> [Connection] {
        acceptSource?.cancel()
        servers.sync {
            serverSources.values.forEach { $0.cancel() }
            serverSources.removeAll()
        }
        close(listener)
        lock.lock()
        defer { lock.unlock() }
        return records
    }
}
