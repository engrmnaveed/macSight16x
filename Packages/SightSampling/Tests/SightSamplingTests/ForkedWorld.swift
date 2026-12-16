// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling

/// A made-up process tree under a shell that forks, runs other programs, opens and closes sockets, hands sockets to its
/// children and exits, with pids that come round again: for the fork watch's property tests. Every value is invented.
struct ForkedWorld {
    struct Process {
        var key: ProcessKey
        var parent: ProcessKey?
        var program: String
        var owner: UInt32
        var sockets: Set<UInt64>
    }

    static let shell = Fixture.key(10)

    var random: SeededGenerator
    /// The live processes, by pid.
    private(set) var live: [Int32: Process] = [:]
    private var nextPID: Int32 = 100
    private var nextStart: Int64 = 10
    private var nextSocket: UInt64 = 1
    private var programs = 0

    init(seed: UInt64) {
        random = SeededGenerator(state: seed)
        live[10] = Process(
            key: Self.shell,
            parent: Fixture.launchd,
            program: "example-shell",
            owner: Fixture.person,
            sockets: []
        )
    }

    /// One change: a fork, an exec, an exit, a socket opened or closed, or nothing.
    mutating func step() {
        let pids = live.keys.sorted()
        let pid = pids[random.below(pids.count)]
        guard var process = live[pid] else { return }
        switch random.below(10) {
        case 0 ... 2:
            fork(from: process)
        case 3:
            programs += 1
            process.program = "example-\(programs % 4)"
            live[pid] = process
        case 4 where pid != 10, 5 where pid != 10:
            live[pid] = nil
        case 6, 7:
            process.sockets.insert(nextSocket)
            nextSocket += 1
            live[pid] = process
        case 8 where !process.sockets.isEmpty:
            process.sockets.remove(process.sockets.sorted()[random.below(process.sockets.count)])
            live[pid] = process
        default:
            break
        }
    }

    /// A child of `parent`, on a new pid or now and then on one that came round again, holding some of its sockets.
    private mutating func fork(from parent: Process) {
        var pid = nextPID
        if random.chance(15), let reused = (100 ..< nextPID).filter({ live[$0] == nil }).randomElement(using: &random) {
            pid = reused
        } else {
            nextPID += 1
        }
        nextStart += 1
        let owner = random.chance(10) ? Fixture.other : Fixture.person
        live[pid] = Process(
            key: Fixture.key(pid, started: nextStart),
            parent: parent.key,
            program: parent.program,
            owner: owner,
            sockets: owner == Fixture.person ? parent.sockets.filter { _ in random.chance(50) } : []
        )
    }

    func facts(_ process: Process) -> ProcessFacts {
        Fixture.facts(process.key, parent: process.parent, program: process.program, owner: process.owner)
    }

    func sockets(_ process: Process) -> [SocketReading] {
        process.sockets.sorted().map { handle in
            Fixture.connected(handle, local: UInt16(40000 + handle % 20000), to: Fixture.remote(UInt8(handle % 200)))
        }
    }

    /// What a whole look reads: every live process, and the sockets of the person's, now and then refused, so that a
    /// connection is no longer sighted until a look or a round reads its holder again.
    mutating func look() -> LookFindings {
        let processes = live.values.sorted { $0.key.pid < $1.key.pid }
        var sockets: [ProcessKey: SocketsReading] = [:]
        for process in processes where process.owner == Fixture.person {
            sockets[process.key] = random.chance(10) ? .failed(.refused) : .complete(self.sockets(process))
        }
        return LookFindings(processes: Fixture.list(processes.map(facts)), signing: [:], sockets: sockets)
    }

    /// What a round reads: some of the processes the state knows read again, some live processes it does not know
    /// found as new children, the exits of some it knows that are gone, and the sockets of the person's processes it
    /// identified.
    mutating func round(knowing state: SamplingState) -> RoundFindings {
        let known = Set(state.running.keys).union(state.waiting.keys)
        var found = RoundFindings()
        for key in known.sorted(by: SamplingState.keyOrder) where random.chance(30) {
            if let process = live[key.pid] {
                found.rereads[key] = ProcessReading(pid: key.pid, facts: .success(facts(process)))
            } else {
                found.rereads[key] = ProcessReading(pid: key.pid, facts: .failure(.gone))
            }
        }
        for key in known.sorted(by: SamplingState.keyOrder) where live[key.pid]?.key != key && random.chance(30) {
            found.exits.append(key)
        }
        let knownPIDs = Set(known.map(\.pid))
        for process in live.values.sorted(by: { $0.key.pid < $1.key.pid })
            where !knownPIDs.contains(process.key.pid) && random.chance(50)
        {
            found.children.append(ProcessReading(pid: process.key.pid, facts: .success(facts(process))))
        }
        var identified = found.children.compactMap { try? $0.facts.get() }
        for (key, reading) in found.rereads {
            if case let .success(facts) = reading.facts, facts.key == key {
                identified.append(facts)
            }
        }
        for facts in identified where facts.ownerUserID == .known(Fixture.person) {
            if let process = live[facts.key.pid], random.chance(95) {
                found.sockets[facts.key] = .complete(sockets(process))
            } else {
                found.sockets[facts.key] = random.chance(50) ? .failed(.refused) : .failed(.gone)
            }
        }
        return found
    }

    /// Whether the world holds this process now, with the facts the record states.
    func holds(_ process: ObservedProcess) -> Bool {
        guard let live = live[process.key.pid], live.key == process.key else { return false }
        return process.executablePath == Fixture.path(live.program)
    }

    /// Whether a live process holds this connection's socket now.
    func holds(_ connection: ObservedConnection) -> Bool {
        guard case let .known(remote) = connection.remote,
              case let .known(local) = connection.local else { return false }
        return live.values.contains { process in
            sockets(process).contains { $0.local == local && $0.state == .connected(remote: remote) }
        }
    }
}
