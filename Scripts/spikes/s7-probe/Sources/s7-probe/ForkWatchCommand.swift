// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// `forkwatch`: can documented process events narrow the sampling gap for the children of a
/// process we already know about (an agent's session root)?
///
/// A shell stands in for the agent. It runs `curl` against a listener in this process again and
/// again; the listener holds each connection for a set time. Two watchers run side by side:
///   A. a full `libproc` pass once a second, as in `gaps`;
///   B. a kqueue `EVFILT_PROC` watch on the shell (`NOTE_FORK`, documented in kqueue(2)) that
///      looks at each new child at once and keeps looking every few milliseconds until it exits.
enum ForkWatchCommand {
    static func run(_ options: Options) {
        let count = options.int("count", default: 50)
        Out.section("Short-lived children of a known process: plain polling against fork-triggered looks")
        print("  held for   runs   connections seen     connections seen       child program")
        print("                    by a 1 s poll        by fork-triggered look identified")
        for hold in [0.02, 0.1, 0.3] {
            measure(hold: hold, count: count)
        }
        Out.note("Fork-triggered: on NOTE_FORK from the watched parent, list its children and read")
        Out.note("each new child's sockets every 2 ms until it exits. No entitlement, same user only.")
    }

    private static func measure(hold: Double, count: Int) {
        guard let server = HoldingServer(hold: hold) else {
            print("  could not start a local listener")
            return
        }
        let port = server.port
        // Constant script; the only variable parts are our own integers.
        let script = "i=0; while [ $i -lt \(count) ]; do "
            + "/usr/bin/curl -s -o /dev/null -m 5 http://127.0.0.1:\(port)/; sleep 0.15; i=$((i+1)); done"
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", script]
        do {
            try shell.run()
        } catch {
            print("  could not start the stand-in shell")
            return
        }
        let parent = shell.processIdentifier

        let watcher = ForkWatcher(parent: parent, port: port)
        let thread = Thread { watcher.run() }
        thread.start()

        // Watcher A: one full pass a second.
        var scanner = SocketScanner()
        var polled = Set<SocketKey>()
        let own = getpid()
        let origin = monotonicSeconds()
        var tick = 0
        while shell.isRunning {
            let due = origin + Double(tick)
            let now = monotonicSeconds()
            if due > now {
                Thread.sleep(forTimeInterval: min(due - now, 0.05))
                continue
            }
            for pid in LibProc.allPIDs() where pid != own {
                for socket in scanner.scan(pid: pid).sockets
                    where socket.remote.port == port && socket.remote.address.isLoopback {
                    polled.insert(socket.key)
                }
            }
            tick += 1
        }
        shell.waitUntilExit()
        watcher.stop()
        while !watcher.finished { Thread.sleep(forTimeInterval: 0.01) }
        let accepted = server.finish()
        let result = watcher.result

        let line = String(
            format: "  %5.0f ms   %4d   %4d (%5.1f%%)        %4d (%5.1f%%)          %4d (%5.1f%%)",
            hold * 1000, accepted,
            polled.count, 100 * Double(polled.count) / Double(max(accepted, 1)),
            result.connections, 100 * Double(result.connections) / Double(max(accepted, 1)),
            result.identified, 100 * Double(result.identified) / Double(max(accepted, 1))
        )
        print(line)
    }
}

/// Watches one parent with kqueue and looks at each child as soon as it is forked.
///
/// `@unchecked Sendable`: `run` owns all of the state on its own thread. Other threads only
/// set `stopRequested` and read the results after `finished` is true, all under `lock`.
private final class ForkWatcher: @unchecked Sendable {
    struct Result {
        var connections = 0
        var identified = 0
        var children = 0
    }

    private let parent: pid_t
    private let port: UInt16
    private let lock = NSLock()
    private var stopRequested = false
    private var done = false
    private var outcome = Result()

    init(parent: pid_t, port: UInt16) {
        self.parent = parent
        self.port = port
    }

    var finished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return done
    }

    var result: Result {
        lock.lock()
        defer { lock.unlock() }
        return outcome
    }

    func stop() {
        lock.lock()
        stopRequested = true
        lock.unlock()
    }

    private var shouldStop: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopRequested
    }

    func run() {
        struct Child {
            var sawConnection = false
            var identified = false
        }
        var result = Result()
        defer {
            lock.lock()
            outcome = result
            done = true
            lock.unlock()
        }
        let queue = kqueue()
        guard queue >= 0 else { return }
        defer { close(queue) }
        var change = kevent(
            ident: UInt(parent), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ENABLE),
            fflags: UInt32(NOTE_FORK) | NOTE_EXIT, data: 0, udata: nil
        )
        guard kevent(queue, &change, 1, nil, 0, nil) == 0 else { return }

        var scanner = SocketScanner()
        var active: [pid_t: Child] = [:]
        var known = Set<pid_t>()
        var parentGone = false
        var event = kevent()
        while true {
            // Sleep until the parent forks; while a child is alive, look again every 2 ms.
            var timeout = active.isEmpty
                ? timespec(tv_sec: 0, tv_nsec: 100_000_000)
                : timespec(tv_sec: 0, tv_nsec: 2_000_000)
            let ready = kevent(queue, nil, 0, &event, 1, &timeout)
            if ready > 0 {
                if event.fflags & NOTE_EXIT != 0 { parentGone = true }
                if event.fflags & UInt32(NOTE_FORK) != 0 {
                    for child in Self.children(of: parent) where !known.contains(child) {
                        known.insert(child)
                        active[child] = Child()
                        result.children += 1
                    }
                }
            }
            for (pid, state) in active {
                var child = state
                let sockets = scanner.scan(pid: pid)
                if sockets.listErrno != 0 {
                    if child.sawConnection { result.connections += 1 }
                    if child.identified { result.identified += 1 }
                    active.removeValue(forKey: pid)
                    continue
                }
                if sockets.sockets.contains(where: { $0.remote.port == port && $0.remote.address.isLoopback }) {
                    child.sawConnection = true
                }
                if !child.identified, let path = LibProc.path(pid), path.hasSuffix("/curl") {
                    child.identified = true
                }
                active[pid] = child
            }
            if active.isEmpty, parentGone || shouldStop { break }
        }
    }

    private static func children(of parent: pid_t) -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 256)
        let count = pids.withUnsafeMutableBytes { raw in
            proc_listchildpids(parent, raw.baseAddress, Int32(raw.count))
        }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }
}

/// A listener on 127.0.0.1 that answers each connection after a fixed delay, then closes it.
///
/// `@unchecked Sendable`: everything runs on the one serial queue except `acceptedCount`,
/// which is read and written under `lock`.
private final class HoldingServer: @unchecked Sendable {
    let port: UInt16
    private let listener: Int32
    private let hold: Double
    private let queue = DispatchQueue(label: "s7-probe.holding-server")
    private let lock = NSLock()
    private var acceptedCount = 0
    private var source: DispatchSourceRead?

    init?(hold: Double) {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, size) }
        }
        guard bound == 0, listen(descriptor, 128) == 0 else {
            close(descriptor)
            return nil
        }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        listener = descriptor
        port = LoopbackPair.localPort(of: descriptor)
        self.hold = hold
        let read = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        read.setEventHandler { [weak self] in self?.acceptPending() }
        read.resume()
        source = read
    }

    private func acceptPending() {
        while true {
            let accepted = accept(listener, nil, nil)
            guard accepted >= 0 else { return }
            lock.lock()
            acceptedCount += 1
            lock.unlock()
            queue.asyncAfter(deadline: .now() + hold) {
                let reply = Array("HTTP/1.0 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                _ = reply.withUnsafeBytes { send(accepted, $0.baseAddress, $0.count, 0) }
                close(accepted)
            }
        }
    }

    /// Stops listening and returns how many connections were accepted.
    func finish() -> Int {
        source?.cancel()
        queue.sync {}
        close(listener)
        lock.lock()
        defer { lock.unlock() }
        return acceptedCount
    }
}
