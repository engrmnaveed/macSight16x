// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling

/// A small seeded random number generator (SplitMix64), so any failing world can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(max(1, bound)))
    }

    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }
}

/// A made-up Mac for the sampler's property tests: processes that fork, exec and exit, pids that come back, sockets
/// that open and close and are shared after a fork, and a wall clock that can be set back or forward. Everything is
/// invented; nothing reads the Mac the tests run on.
struct SimulatedMac {
    static let programs = [
        "example-agent", "example-shell", "example-tool", "example-node", "example-git", "example-curl",
        "example-daemon",
    ]
    static let folders = ["/Volumes/Projects/example", "/Volumes/Projects/other", "/tmp/example"]

    struct Process {
        var key: ProcessKey
        var parent: ProcessKey
        var owner: UInt32
        var program: Int
        var folder: Int
        var sockets: [UInt64]
    }

    struct Socket {
        var transport: Transport
        var local: Endpoint
        var state: SocketState
        /// Which side opened it, for a connected socket.
        var direction: Direction?
    }

    /// Everything one process ever was, to tell a fact the world held from one it did not.
    struct History {
        var paths: Set<String> = []
        var folders: Set<String> = []
        var parents: Set<ProcessKey> = []
        var owners: Set<UInt32> = []
        var signings: Set<SigningIdentity> = []
        var sockets: [SocketIdentity: Direction] = [:]
    }

    var random: SeededGenerator
    var alive: [Int32: Process] = [:]
    var sockets: [UInt64: Socket] = [:]
    var history: [ProcessKey: History] = [:]
    /// Pids that went to a new process after the one before had exited.
    var reusedPIDs: Set<Int32> = []
    var exitedPIDs: Set<Int32> = []
    /// The time on the continuous clock, in milliseconds from the provider's start.
    var now: Int64 = 0
    /// How far the wall clock is from the continuous one, in microseconds: changed when the clock is set.
    var wallShift: Int64 = 0
    var nextHandle: UInt64 = 1
    var usedKeys: Set<ProcessKey> = []
    var cases: Set<String> = []

    static let launchd = Fixture.launchd

    init(seed: UInt64) {
        random = SeededGenerator(state: seed ^ 0x5EED_0000)
        for _ in 0 ..< 4 + random.below(6) {
            fork(from: nil)
        }
        for _ in 0 ..< 6 {
            step()
        }
    }

    static func path(_ program: Int) -> String {
        "/opt/example/bin/\(programs[program])"
    }

    /// A program's short name, which two of them share.
    static func name(_ program: Int) -> String {
        programs[program == 5 ? 2 : program]
    }

    /// The identifier a program was built with.
    static func identifier(_ program: Int) -> UUID {
        UUID(uuid: (0x5A, 0x3F, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, UInt8(program)))
    }

    static func signing(_ program: Int) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString("com.example.\(programs[program])"),
            teamIdentifier: program == 6 ? nil : ObservedString("EXAMPLETM1"),
            isPlatformBinary: program == 6,
            isAdHoc: false,
            validity: .anchoredToApple
        )
    }

    /// The wall clock now, in microseconds, as the kernel would stamp a new process.
    var wallMicroseconds: Int64 {
        Fixture.start.timeIntervalSince1970.microseconds + now * 1000 + wallShift
    }

    // MARK: - What happens between two looks

    /// Lets time pass to `time`, with things happening on the way.
    mutating func advance(to time: Int64, busy: Bool) {
        let span = max(0, time - now)
        let count = min(busy ? 40 : 12, Int(span / 400) + random.below(3))
        var moments = (0 ..< count).map { _ in now + Int64(random.below(Int(max(1, span)))) }
        moments.sort()
        for moment in moments {
            now = moment
            step()
        }
        now = max(now, time)
    }

    mutating func step() {
        let roll = random.below(100)
        switch roll {
        case ..<22: fork(from: pickAlive())
        case ..<30: exec(pickAlive())
        case ..<44: exit(pickLeafOften())
        case ..<62: open(in: pickAlive())
        case ..<76: close(in: pickAlive())
        case ..<82: listen(in: pickAlive())
        case ..<86: changeFolder(pickAlive())
        case ..<88: setWallClock()
        default: fork(from: alive.isEmpty ? nil : pickAlive())
        }
    }

    mutating func pickAlive() -> Process? {
        let pids = alive.keys.sorted()
        guard !pids.isEmpty else { return nil }
        return alive[pids[random.below(pids.count)]]
    }

    mutating func pickLeafOften() -> Process? {
        let leaves = alive.values.filter { process in !alive.values.contains { $0.parent == process.key } }
            .map(\.key.pid).sorted()
        if !leaves.isEmpty, random.chance(70) {
            return alive[leaves[random.below(leaves.count)]]
        }
        return pickAlive()
    }

    /// A new process under `parent`, or under launchd. It may share some of its parent's sockets.
    mutating func fork(from parent: Process?) {
        guard alive.count < 60 else { return }
        var pid: Int32 = 0
        for _ in 0 ..< 8 {
            let candidate = Int32(2 + random.below(70))
            if alive[candidate] == nil {
                pid = candidate
                break
            }
        }
        guard pid != 0 else { return }
        var key = ProcessKey(pid: pid, startMicroseconds: wallMicroseconds)
        while usedKeys.contains(key) {
            key = ProcessKey(pid: pid, startMicroseconds: key.startMicroseconds + 1)
        }
        usedKeys.insert(key)
        if exitedPIDs.contains(pid) {
            reusedPIDs.insert(pid)
        }
        let isDaemon = parent == nil && random.chance(20)
        var process = Process(
            key: key,
            parent: parent?.key ?? Self.launchd,
            owner: isDaemon ? Fixture.other : (parent?.owner ?? Fixture.person),
            program: isDaemon ? 6 : (parent?.program ?? random.below(6)),
            folder: parent?.folder ?? random.below(Self.folders.count),
            sockets: []
        )
        if let parent, random.chance(30) {
            process.sockets = parent.sockets.filter { _ in random.chance(50) }
            if !process.sockets.isEmpty {
                cases.insert("socket shared after a fork")
            }
        }
        alive[pid] = process
        note(process)
    }

    mutating func exec(_ process: Process?) {
        guard var process else { return }
        process.program = random.below(Self.programs.count - 1)
        // Now and then the new program runs as another account, and the process leaves the person's scope.
        if random.chance(10) {
            process.owner = Fixture.other
        }
        alive[process.key.pid] = process
        note(process)
    }

    mutating func exit(_ process: Process?) {
        guard let process, alive[process.key.pid]?.key == process.key else { return }
        alive[process.key.pid] = nil
        exitedPIDs.insert(process.key.pid)
        for handle in process.sockets where !alive.values.contains(where: { $0.sockets.contains(handle) }) {
            sockets[handle] = nil
        }
        // Its children are handed to launchd at once.
        for pid in alive.keys.sorted() where alive[pid]?.parent == process.key {
            alive[pid]?.parent = Self.launchd
            if let child = alive[pid] {
                note(child)
            }
        }
    }

    /// An outbound connection, or one accepted on a port the process listens on.
    mutating func open(in process: Process?) {
        guard var process else { return }
        let handle = nextHandle
        nextHandle += 1
        let listeners = process.sockets.filter { sockets[$0]?.state == .listening }
        let remote = Endpoint(
            address: .ipv4(203, 0, 113, UInt8(1 + random.below(200))),
            port: UInt16(40000 + random.below(20000))
        )
        if let listener = listeners.first, let port = sockets[listener]?.local.port, random.chance(40) {
            sockets[handle] = Socket(
                transport: .tcp,
                local: Endpoint(address: Fixture.localAddress, port: port),
                state: .connected(remote: remote),
                direction: .inbound
            )
            cases.insert("inbound connection")
        } else {
            sockets[handle] = Socket(
                transport: random.chance(80) ? .tcp : .udp,
                local: Endpoint(address: Fixture.localAddress, port: UInt16(50000 + random.below(9000))),
                state: .connected(remote: Endpoint(address: remote.address, port: 443)),
                direction: .outbound
            )
        }
        process.sockets.append(handle)
        alive[process.key.pid] = process
        note(process)
    }

    mutating func close(in process: Process?) {
        guard var process, !process.sockets.isEmpty else { return }
        let handle = process.sockets.remove(at: random.below(process.sockets.count))
        alive[process.key.pid] = process
        if !alive.values.contains(where: { $0.sockets.contains(handle) }) {
            sockets[handle] = nil
        }
    }

    mutating func listen(in process: Process?) {
        guard var process else { return }
        let handle = nextHandle
        nextHandle += 1
        sockets[handle] = Socket(
            transport: .tcp,
            local: Endpoint(address: Fixture.wildcard, port: UInt16(8000 + random.below(50))),
            state: .listening,
            direction: nil
        )
        process.sockets.append(handle)
        alive[process.key.pid] = process
    }

    mutating func changeFolder(_ process: Process?) {
        guard var process else { return }
        process.folder = random.below(Self.folders.count)
        alive[process.key.pid] = process
        note(process)
    }

    /// The person, or the network's time service, sets the Mac's clock back or forward.
    mutating func setWallClock() {
        let shift: Int64 = [-3_600_000_000, -86_400_000_000, 3_600_000_000, 600_000_000][random.below(4)]
        wallShift += shift
        cases.insert(shift < 0 ? "wall clock set back" : "wall clock set forward")
    }

    mutating func note(_ process: Process) {
        var record = history[process.key] ?? History()
        record.paths.insert(Self.path(process.program))
        record.folders.insert(Self.folders[process.folder])
        record.parents.insert(process.parent)
        record.owners.insert(process.owner)
        record.signings.insert(Self.signing(process.program))
        for handle in process.sockets {
            if let socket = sockets[handle], case let .connected(remote) = socket.state,
               let direction = socket.direction
            {
                let identity = SocketIdentity(
                    handle: SocketHandle(handle),
                    transport: socket.transport,
                    local: socket.local,
                    remote: remote
                )
                record.sockets[identity] = direction
            }
        }
        history[process.key] = record
    }
}

private extension TimeInterval {
    var microseconds: Int64 {
        Int64((self * 1_000_000).rounded())
    }
}
