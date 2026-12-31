// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore

/// The stand-ins at work, as one run of the lab has them: who was started by whom, and how an order reaches each.
///
/// Every one is a child of the lab's, or below one. The lab holds the writing end of their lifeline, so they end when
/// it stops them, and when it is gone.
final class LabStage {
    /// How many stand-ins are in the chain at whose end `LabOwner.deep` is. One walk of the resolver goes up 32.
    static let depth = 36

    /// Who is on a stage.
    enum Cast: Sendable {
        /// Every owner there is.
        case everyone
        /// The agent of `LabOwner.first` alone, with so many shells that it keeps.
        case oneAgent(shells: Int)

        /// How many of them are agents.
        var agents: Int {
            switch self {
            case .everyone: 4
            case .oneAgent: 1
            }
        }
    }

    /// Where an order goes: one of the lab's own children, and from there on which child of each.
    private struct Route {
        let root: Int
        let path: [Int]
    }

    private let folder: LabFolder
    private let clock: LabClock
    private let processes: LabProcesses
    private var roots: [LabChild] = []
    /// What tells the stand-ins that the lab is there (`StandIn`): they have the reading end. The system closes the
    /// writing end when this process ends, however it does.
    private let lifeline: (read: Int32, write: Int32)
    /// What each of the lab's own children wrote that was not read as a whole line yet.
    private var written: [[UInt8]] = []

    /// Who opens the lasting connections of each owner, and who starts its shells.
    private var openers: [LabOwner: Route] = [:]
    private var shells: [LabOwner: Route] = [:]

    /// The session of each owner that is in one.
    private(set) var sessions: [LabOwner: SessionRoot] = [:]
    /// The browser's process.
    private(set) var browser: ProcessKey?
    /// When each session's agent had started.
    private(set) var started: [SessionRoot: Duration] = [:]

    /// Makes an empty stage. Whoever makes one ends it with `stop()`.
    init(folder: LabFolder, clock: LabClock, processes: LabProcesses) throws {
        lifeline = try LabChild.pipe()
        self.folder = folder
        self.clock = clock
        self.processes = processes
    }

    // MARK: - Starting

    /// Starts them all, one after another.
    func start(_ cast: Cast) async throws {
        let first = try await startRoot(.agentOne)
        sessions[.first] = first.session
        shells[.first] = first.route
        if case let .oneAgent(shells) = cast {
            for _ in 0 ..< shells {
                send(.keepShell, to: first.route)
            }
            return
        }
        openers[.first] = try await startChild(.worker, of: first.route, 0).route

        let inside = try await startChild(.agentTwo, of: first.route, 1)
        sessions[.inside] = inside.session
        shells[.inside] = inside.route
        openers[.inside] = try await startChild(.worker, of: inside.route, 0).route

        let beside = try await startRoot(.agentOne)
        sessions[.beside] = beside.session
        shells[.beside] = beside.route
        openers[.beside] = try await startChild(.worker, of: beside.route, 0).route
        var last = beside.route
        for level in 0 ..< Self.depth {
            last = try await startChild(.worker, of: last, level == 0 ? 1 : 0).route
        }
        sessions[.deep] = beside.session
        shells[.deep] = last
        openers[.deep] = last

        let leaving = try await startRoot(.agentOne)
        sessions[.outlived] = leaving.session
        let staying = try await startChild(.worker, of: leaving.route, 0).route
        shells[.outlived] = staying
        openers[.outlived] = staying

        let program = try await startRoot(.worker).route
        shells[.program] = program
        openers[.program] = program

        let web = try await startRoot(.browser)
        browser = web.key
        openers[.browser] = web.route
    }

    private struct Started {
        let route: Route
        let key: ProcessKey
        let session: SessionRoot?
    }

    private func startRoot(_ name: StandInName) async throws -> Started {
        let child = try LabChild(
            folder.path(of: name), [StandIn.argument], hasInput: true, output: .pipe, lifeline: lifeline.read
        )
        roots.append(child)
        written.append([])
        return try await arrived(name, at: Route(root: roots.count - 1, path: []))
    }

    private func startChild(_ name: StandInName, of parent: Route, _ place: Int) async throws -> Started {
        send(.start(name), to: parent)
        return try await arrived(name, at: Route(root: parent.root, path: parent.path + [place]))
    }

    /// Waits until the stand-in just started says that it runs. They are started one at a time, so the next line is
    /// its.
    private func arrived(_ name: StandInName, at route: Route) async throws -> Started {
        let pid = try await nextPID(from: route.root)
        guard let key = processes.add(pid) else { throw LabFailure.notMade("a stand-in's key") }
        let session = LabAgents.key(of: name).map { SessionRoot(process: key, agent: $0, rule: .codeSignature) }
        if let session {
            started[session] = clock.now
        }
        return Started(route: route, key: key, session: session)
    }

    private func nextPID(from root: Int) async throws -> pid_t {
        let limit = clock.now + LabRun.hangs
        while clock.now < limit {
            if let end = written[root].firstIndex(of: UInt8(ascii: "\n")) {
                let line = String(bytes: written[root][..<end], encoding: .ascii) ?? ""
                written[root].removeSubrange(...end)
                guard line.hasPrefix("started "), let pid = pid_t(line.dropFirst(8)) else {
                    throw LabFailure.notMade("a stand-in")
                }
                return pid
            }
            guard readOutput(of: root) else { throw LabFailure.notMade("a stand-in") }
            try await Task.sleep(for: .milliseconds(2))
        }
        throw LabFailure.notInTime("a stand-in's start")
    }

    /// Reads what a stand-in wrote until now; `false` once its output is closed.
    private func readOutput(of root: Int) -> Bool {
        var ready = pollfd(fd: roots[root].output, events: Int16(POLLIN), revents: 0)
        guard poll(&ready, 1, 0) == 1 else { return true }
        var chunk = [UInt8](repeating: 0, count: 256)
        let count = chunk.withUnsafeMutableBytes { read(ready.fd, $0.baseAddress, $0.count) }
        written[root] += chunk[..<max(0, count)]
        return count > 0
    }

    // MARK: - Orders

    /// Has an owner make what is planned, some time from now, on the server's port for it.
    func order(_ planned: PlannedOrder, in wait: Duration, from server: LabServer) {
        let after = Int((max(.zero, wait) / .milliseconds(1)).rounded())
        guard let port = server.ports[planned.owner],
              let request = LabRequest(token: server.token, number: planned.first, hold: planned.hold)
        else { return }
        let target = LabTarget(port: port, request: request)
        switch planned.maker {
        case .lasting, .drill:
            openers[planned.owner].map { send(.open(target, after: after), to: $0) }
        case let .child(atOnce):
            shells[planned.owner].map { send(.shell(target, count: atOnce, after: after), to: $0) }
        case .command:
            shells[planned.owner].map { send(.run(target, after: after), to: $0) }
        }
    }

    /// Has the agent of `LabOwner.outlived` quit. Its child has to have every order by now: nobody passes one on after.
    func quitAgent() {
        guard let route = openers[.outlived] else { return }
        send(.quit, to: Route(root: route.root, path: []))
    }

    private func send(_ order: StandInOrder, to route: Route) {
        let passedOn = route.path.reversed().reduce(order) { .tell($1, $0) }
        roots[route.root].send(passedOn.line)
    }

    // MARK: - Ending

    /// Tells every stand-in to finish and exit, and waits ten seconds for the lab's own children. Then it lets go of
    /// the lifeline, at which every one that is left ends what it started and itself; one that has not after five more
    /// is killed. It blocks for as long: whatever ends a run, a cancelled task too, what was started has to be ended.
    /// Called once: it closes what it holds.
    func stop() {
        for index in roots.indices {
            roots[index].closeInput()
            roots[index].closeOutput()
        }
        var left = roots.map(\.pid)
        waitFor(&left, atMost: .seconds(10))
        close(lifeline.write)
        close(lifeline.read)
        waitFor(&left, atMost: .seconds(5))
        left.forEach { kill($0, SIGKILL) }
        waitFor(&left, atMost: .seconds(5))
        roots = []
    }

    private func waitFor(_ children: inout [pid_t], atMost limit: Duration) {
        let end = clock.now + limit
        while !children.isEmpty, clock.now < end {
            children.removeAll { pid in
                var status: Int32 = 0
                return waitpid(pid, &status, WNOHANG) != 0
            }
            usleep(5000)
        }
    }
}
