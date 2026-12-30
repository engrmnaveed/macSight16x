// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// A stand-in at work: it takes orders from its standard input until that is closed, finishes what it has, waits for
/// the
/// shells it started, and exits.
///
/// **When the lab is gone it does nothing more.** Its input does not tell it so: the agent above it holds that, and one
/// of the agents quits on purpose. It has a lifeline for it, a pipe that nobody writes to and whose writing end the lab
/// alone holds. The system closes that end when the lab ends, in whatever way, and every stand-in sees it at once. It
/// then ends its shells with their `curl`s, and itself, since the server's port may be somebody else's by now.
///
/// It says that it runs with one line on its output, `started PID`. The stand-ins it starts share that output, so the
/// lab learns of each, however deep it is.
struct StandIn {
    /// The argument that makes the lab's program a stand-in.
    static let argument = "stand-in"

    /// The descriptor of its lifeline: the first after the three that every program has.
    static let lifeline: Int32 = 3

    /// How long it waits at the most before it looks whether a shell has ended, in milliseconds. One that has ended
    /// stays among its children until then, where the fork watch would find it.
    private static let shellsAreLookedAtEvery: Int32 = 5

    static let curl = "/usr/bin/curl"
    static let shell = "/bin/sh"

    /// An order whose time is still to come.
    private struct Later {
        let due: UInt64
        let order: StandInOrder
    }

    /// The folder all stand-ins are in, with a slash at its end.
    private let folder: String
    private var received: [UInt8] = []
    private var isInputOver = false
    private var isLabGone = false
    private var later: [Later] = []
    private var children: [LabChild] = []
    private var sockets: Set<Int32> = []
    /// The shells that run, each with a process group of its own. A shell is taken out once it was waited for, and
    /// until
    /// then the system gives its number to no other process: so what is ended by these numbers is its own.
    private var shells: Set<pid_t> = []

    /// Makes the stand-in that runs as the program at a path, or `nil` where that is none of the lab's.
    init?(program: String) {
        guard let name = StandInName.allCases.first(where: { program.hasSuffix("/" + $0.path) }) else { return nil }
        folder = String(program.dropLast(name.path.count))
    }

    /// Says that it runs, and works until there is nothing more to do or the lab is gone.
    mutating func run() {
        let line = Array("started \(getpid())\n".utf8)
        _ = line.withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }
        while !isInputOver || !later.isEmpty || !sockets.isEmpty || !shells.isEmpty {
            waitForSomething()
            guard !isLabGone else {
                shells.forEach { kill(-$0, SIGKILL) }
                return
            }
            shells = shells.filter { shell in
                var status: Int32 = 0
                return waitpid(shell, &status, WNOHANG) == 0
            }
            let now = Self.now()
            let due = later.filter { $0.due <= now }
            later.removeAll { $0.due <= now }
            due.sorted { $0.due < $1.due }.forEach { perform($0.order) }
        }
    }

    /// Waits for a line, for a server's answer, for the next order that is due, for the end of a shell, and for the end
    /// of the lab.
    private mutating func waitForSomething() {
        let descriptors = [Self.lifeline] + (isInputOver ? [] : [STDIN_FILENO]) + sockets
        var watched = descriptors.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        let now = Self.now()
        var waits = later.map { Int32(clamping: $0.due > now ? ($0.due - now + 999_999) / 1_000_000 : 0) }
        if !shells.isEmpty {
            waits.append(Self.shellsAreLookedAtEvery)
        }
        guard poll(&watched, nfds_t(watched.count), waits.min() ?? -1) > 0 else { return }
        // Nobody writes to the lifeline, so whatever comes of it is its end. One that was never there reads the same.
        isLabGone = watched[0].revents != 0
        for one in watched.dropFirst() where one.revents != 0 && !isLabGone {
            if one.fd == STDIN_FILENO {
                takeInput()
            } else {
                takeAnswer(from: one.fd)
            }
        }
    }

    private mutating func takeInput() {
        var chunk = [UInt8](repeating: 0, count: 65536)
        let count = chunk.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress, $0.count) }
        guard count > 0 else {
            isInputOver = count == 0 || errno != EINTR
            return
        }
        received += chunk[..<count]
        while let end = received.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(bytes: received[..<end], encoding: .ascii)
            received.removeSubrange(...end)
            if let order = line.flatMap(StandInOrder.init(line:)) {
                take(order)
            }
        }
    }

    /// The server sends nothing until it answers, and closes with it: the connection is over then.
    private mutating func takeAnswer(from socket: Int32) {
        var chunk = [UInt8](repeating: 0, count: 256)
        let count = chunk.withUnsafeMutableBytes { read(socket, $0.baseAddress, $0.count) }
        if count <= 0, count == 0 || errno != EINTR {
            close(socket)
            sockets.remove(socket)
        }
    }

    private mutating func take(_ order: StandInOrder) {
        switch order {
        case let .open(_, after), let .shell(_, _, after):
            later.append(Later(due: Self.now() + UInt64(after) * 1_000_000, order: order))
        case .start, .tell, .quit:
            perform(order)
        }
    }

    private mutating func perform(_ order: StandInOrder) {
        switch order {
        case let .open(target, _):
            guard let socket = try? Loopback.connect(to: target.port) else { return }
            _ = target.request.bytes.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
            sockets.insert(socket)
        case let .shell(target, count, _):
            let script = Self.script(target, count: count)
            let shell = try? LabChild(
                Self.shell, ["-c", script], hasInput: false, output: .nothing, leadsGroup: true
            )
            if let shell {
                shells.insert(shell.pid)
            }
        case let .start(name):
            guard children.count < StandInOrder.mostChildren else { return }
            let child = try? LabChild(
                folder + name.path, [Self.argument], hasInput: true, output: .inherited, lifeline: Self.lifeline
            )
            if let child {
                children.append(child)
            }
        case let .tell(child, order):
            guard children.indices.contains(child) else { return }
            children[child].send(order.line)
        case .quit:
            exit(0)
        }
    }

    /// What a shell is given: `curl` by its path, reading no settings file, for addresses made of digits alone.
    /// Something always comes after it, or the shell would run `curl` in its own place and not as its child.
    static func script(_ target: LabTarget, count: Int) -> String {
        let runs = (0 ..< count).compactMap { target.numbered(target.request.number + $0) }.map { one in
            "\(curl) -q -s -o /dev/null -m \(target.request.hold / 1000 + 20) \(one.address)"
        }
        return count == 1 ? runs.joined() + "; :" : runs.joined(separator: " & ") + " & wait"
    }

    private static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }
}
