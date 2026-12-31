// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

/// A stand-in at work: it takes orders from its standard input until that is closed, finishes what it has, waits for
/// the shells it started, and exits.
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

    /// How long it goes on ending its shells at the most, once the lab is gone. It takes milliseconds, and more on a
    /// busy Mac. `LabStage.stop()` gives a stand-in five seconds from the same moment and then kills it, so it has to
    /// be over by itself before that.
    static let endsShellsWithin: Duration = .seconds(4)

    /// Its exit status when that was not enough and it left something running. Nobody reads its output by then, a
    /// write there could end it by a signal, and its errors go nowhere: the status still reaches whoever waits for it.
    /// The lab's own statuses go up to 4.
    static let leftSomething: Int32 = 5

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
    /// The shells that run, each with a process group of its own. A shell is taken out once it was waited for, and the
    /// system gives its number to no other process until then: so what is ended by these numbers is its own.
    private var shells: Set<pid_t> = []
    /// The shells it keeps, each of which leads a group of its own too. They are not among `shells` until their input
    /// is closed: they stay as long as there are orders, so nothing has to look every few milliseconds whether one has
    /// ended.
    private var keptShells: [LabChild] = []
    /// How many commands the kept shells were given.
    private var commandsGiven = 0

    /// Makes the stand-in that runs as the program at a path, or `nil` where that is none of the lab's.
    init?(program: String) {
        guard let name = StandInName.allCases.first(where: { program.hasSuffix("/" + $0.path) }) else { return nil }
        folder = String(program.dropLast(name.path.count))
    }

    /// Says that it runs, and works until there is nothing more to do or the lab is gone. It gives its exit status: 0,
    /// or `leftSomething`.
    mutating func run() -> Int32 {
        let line = Array("started \(getpid())\n".utf8)
        _ = line.withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }
        while !isInputOver || !later.isEmpty || !sockets.isEmpty || !shells.isEmpty {
            waitForSomething()
            guard !isLabGone else {
                return Self.end(shells.union(keptShells.map(\.pid))) ? 0 : Self.leftSomething
            }
            shells = shells.filter { shell in
                var status: Int32 = 0
                return waitpid(shell, &status, WNOHANG) == 0
            }
            let now = Self.now()
            let due = later.filter { $0.due <= now }
            later.removeAll { $0.due <= now }
            due.sorted { $0.due < $1.due }.forEach { perform($0.order) }
            if isInputOver, later.isEmpty {
                letGoOfTheKeptShells()
            }
        }
        return 0
    }

    /// Ends shells, each with all that is in its process group, and waits for them: `false` if some group still had
    /// somebody in it when the time was over.
    ///
    /// One signal to a group is not enough: a `curl` that its shell is just starting can miss it, and would call later.
    /// So a group is signalled until nobody in it is left to take the signal.
    static func end(_ shells: Set<pid_t>, within limit: Duration = endsShellsWithin) -> Bool {
        let clock = LabClock()
        var left = shells
        while true {
            left = left.filter { !hasEnded($0) }
            guard !left.isEmpty, clock.now < limit else { return left.isEmpty }
            usleep(1000)
        }
    }

    /// Signals a shell's group, and waits for the shell once that finds nobody. The system gives the shell's number,
    /// which is the group's too, to no other process until then, and it is not signalled after.
    ///
    /// The order counts: a shell that had ended before the signal starts nobody any more, so whoever it started is in
    /// the group by then.
    private static func hasEnded(_ shell: pid_t) -> Bool {
        var end = siginfo_t()
        // This leaves an ended shell to be waited for. It fails only for one that was waited for already.
        guard waitid(P_PID, id_t(shell), &end, WEXITED | WNOHANG | WNOWAIT) == 0 else { return true }
        // While the shell runs, the number in `end` stays 0. The dead and the dying take no signal: with only them left
        // in the group, it fails.
        guard kill(-shell, SIGKILL) != 0, end.si_pid == shell else { return false }
        var status: Int32 = 0
        waitpid(shell, &status, 0)
        return true
    }

    /// Closes the kept shells' inputs, at which each exits once its last `curl` has ended, and waits for them as for
    /// the others.
    private mutating func letGoOfTheKeptShells() {
        for index in keptShells.indices {
            keptShells[index].closeInput()
            shells.insert(keptShells[index].pid)
        }
        keptShells = []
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
        case let .open(_, after), let .shell(_, _, after), let .run(_, after):
            later.append(Later(due: Self.now() + UInt64(after) * 1_000_000, order: order))
        case .keepShell, .start, .tell, .quit:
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
            if let shell = Self.startShell(Self.script(target, count: count), hasInput: false) {
                shells.insert(shell.pid)
            }
        case .keepShell:
            keepShell()
        case let .run(target, _):
            giveToAKeptShell(target)
        case let .start(name):
            startStandIn(name)
        case let .tell(child, order):
            guard children.indices.contains(child) else { return }
            children[child].send(order.line)
        case .quit:
            exit(0)
        }
    }

    private static func startShell(_ script: String, hasInput: Bool) -> LabChild? {
        try? LabChild(shell, ["-c", script], hasInput: hasInput, output: .nothing, leadsGroup: true)
    }

    private mutating func keepShell() {
        guard keptShells.count < StandInOrder.mostKept else { return }
        if let shell = Self.startShell(Self.keptScript, hasInput: true) {
            keptShells.append(shell)
        }
    }

    private mutating func giveToAKeptShell(_ target: LabTarget) {
        guard !keptShells.isEmpty else { return }
        keptShells[commandsGiven % keptShells.count].send(target.address)
        commandsGiven += 1
    }

    private mutating func startStandIn(_ name: StandInName) {
        guard children.count < StandInOrder.mostChildren else { return }
        let child = try? LabChild(
            folder + name.path, [Self.argument], hasInput: true, output: .inherited, lifeline: Self.lifeline
        )
        if let child {
            children.append(child)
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

    /// What a kept shell is given: it runs `curl` for each address it reads, one after another. Its input is a pipe
    /// from its stand-in alone, which writes addresses made of digits.
    ///
    /// It waits for each, as a shell does for a person's command. One that ran them in the background would not take
    /// note of their ends while it reads: each would stay among its children, to be read again after every look, and
    /// the longer it ran the more the fork watch would spend on commands long over.
    static let keptScript = "while read -r address; do \(curl) -q -s -o /dev/null -m 20 \"$address\" </dev/null; done"

    private static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }
}
