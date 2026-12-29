// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A made-up process stream for the session engine, drawn from a seed, that keeps the contract of a provider with
/// exact times: agents start under terminals, shells and each other, children start still running their parent's
/// program, processes run other agents and path-rule files in their place, change folder and exit, pids go to new
/// processes, parents exit before their children, a start reads as no later than the one before it (the same
/// microsecond, or a wall clock set back), the registry changes, a 33-deep chain appears at one moment, the
/// provider stops observing for a while with no resync after, the subscriber falls behind and gets a resync, and the
/// owner settles between moments when the stream goes quiet. In every second stream the provider's stream also ends now
/// and then, and the owner subscribes again (`reopen()`).
///
/// It is two streams of one world. `events` is what the subscriber was given: where it fell behind, what the provider
/// sent at the next moment was lost, and it got a gap, a resync of the world as it stood then, and the marker in its
/// place. `world.events` is the same world without falling behind: it got what was sent.
struct SessionStreamHistory {
    /// Where the owner settles after an event, because the stream went quiet: before the registry change that follows
    /// the same event, or after it.
    enum QuietSettle {
        case beforeTheChange
        case afterTheChange
    }

    static let programs: [EngineProgram] = [
        .agent, .agent, .otherAgent, .pathAgent, .bot, .shell, .shell, .curl, .node, .tmux, .terminal, .unreadable,
    ]
    /// The programs this stream draws from: those, with six more unreadable ones if many are read late.
    let programs: [EngineProgram]
    static let folders: [String?] = [
        "/Users/example/dev/acme-api", "/Users/example/dev/storefront", "/Users/example", "/", "/tmp/scratch", nil,
    ]

    let seed: UInt64
    var random: SeededGenerator
    /// Draws the start times that read as no later than the latest before them, apart from `random`, so that the rest
    /// of each stream is drawn as it was before they were added.
    var quirks: SeededGenerator
    /// Draws the accounts processes run as, apart from both for the same reason (`SessionStreamHistory+Accounts`).
    var owners: SeededGenerator
    var world = EngineWorld()
    /// What the subscriber was given.
    var events: [ProcessEvent] = []
    /// For each event the subscriber was given that the world without falling behind was given too, or for a resync's
    /// marker, the index of that event, or of the last event the resync stands for, in `world.events`.
    var liveIndex: [Int: Int] = [:]
    /// The index of each resync's marker in `events`.
    var markers: [Int] = []
    /// How many of `world.events` are accounted for in `events`.
    var synced = 0
    /// The latest moment the subscriber was given.
    var deliveredLatest: Date?
    /// Whether the next step must move the clock: a resync's moment is the last of its moment.
    var mustTick = false
    var running: [ProcessKey] = []
    var exited: [ProcessKey] = []
    /// When each process exited, on the world's clock.
    var exitedAt: [ProcessKey: TimeInterval] = [:]
    var programOf: [ProcessKey: EngineProgram] = [:]
    var folderOf: [ProcessKey: String?] = [:]
    /// The recognizer the engine changes to after the event at each index of `events`.
    var registryChanges: [Int: AgentMatcher] = [:]
    /// Where the owner settles after the event at each index of `events`. Only at a moment's end: the next event is at
    /// a later moment, or a gap.
    var quietSettles: [Int: QuietSettle] = [:]
    /// Where the provider's stream ends, after the event at each index of `events`, and the owner subscribes again.
    var streamEnds: Set<Int> = []
    let hasSecondOpenings: Bool
    /// How many moments the subscriber loses each time it falls behind: one, unless told more.
    let lostMoments: ClosedRange<Int>
    var sequence = 1
    var limits = SessionEngineLimits()
    var cases: Set<String> = []

    /// The stream of a seed: one with second openings if the seed is even, unless told to have none. The streams that
    /// have none are drawn as they were before second openings were added.
    init(
        seed: UInt64, steps: Int = 150, secondOpenings: Bool = true, areReadLate: Bool = false,
        lostMoments: ClosedRange<Int> = 1 ... 1
    ) {
        self.seed = seed
        self.lostMoments = lostMoments
        programs = Self.programs + Array(repeating: .unreadable, count: areReadLate ? 6 : 0)
        hasSecondOpenings = secondOpenings && seed.isMultiple(of: 2)
        random = SeededGenerator(state: seed)
        quirks = SeededGenerator(state: seed ^ 0x9E37_79B9_7F4A_7C15)
        owners = SeededGenerator(state: seed ^ 0xD1B5_4A32_D192_ED03)
        if random.chance(25) {
            limits.memoryCapacity = 3 + random.below(10)
        }
        if random.chance(20) {
            limits.exitedLimit = 2 + random.below(6)
        }
        if random.chance(30) {
            limits.endedSessionLimit = random.below(4)
        }
        limits.keptAfterExit = .seconds(random.chance(50) ? 1 + random.below(20) : 60)
        for _ in 0 ..< 2 + random.below(4) {
            start()
        }
        world.events.append(.resynchronized)
        sync()
        for _ in 0 ..< steps {
            step()
            sync()
        }
    }

    mutating func step() {
        if hasSecondOpenings, random.chance(4) {
            reopen()
            return
        }
        // Only where the owner has done nothing after the last event: a change that waits for the next moment would be
        // resolved by the gap at once, as of the moment before, which the same world without falling behind does not.
        if !mustTick, random.chance(4), registryChanges[events.count - 1] == nil,
           quietSettles[events.count - 1] == nil
        {
            fallBehind()
            return
        }
        if random.chance(60) || mustTick {
            quiet()
            world.tick(Double(1 + random.below(40)) / 10)
            mustTick = false
        }
        let roll = random.below(100)
        if roll < 34 || running.isEmpty {
            start()
        } else if roll < 52 {
            exec(nextToRun())
        } else if roll < 57 {
            chdir(running[random.below(running.count)])
        } else if roll < 86 {
            exit(leafOften())
        } else if roll < 89 {
            changeRegistry()
        } else if roll < 90, seed % 3 == 0, !cases.contains("33-deep chain") {
            // One in a third of the streams: every walk below it is long, which is slow to check.
            deepChain(under: running[random.below(running.count)])
        } else if roll >= 97 {
            gap()
        } else {
            start()
        }
    }

    /// Gives the subscriber what the world was given since the last step.
    mutating func sync() {
        for index in synced ..< world.events.count {
            let event = world.events[index]
            liveIndex[events.count] = index
            events.append(event)
            note(event)
        }
        synced = world.events.count
    }

    /// Keeps the latest moment the subscriber was given.
    mutating func note(_ event: ProcessEvent) {
        let moment: Date? = if case let .gap(gap) = event {
            gap.to
        } else {
            Self.moment(of: event)
        }
        if let moment, deliveredLatest.map({ moment > $0 }) ?? true {
            deliveredLatest = moment
        }
    }

    /// Sometimes the owner settles here, as the moment under way ends: the stream goes quiet before the next one.
    mutating func quiet() {
        guard random.chance(25) else { return }
        let index = events.count - 1
        quietSettles[index] = registryChanges[index] == nil ? .beforeTheChange : .afterTheChange
        cases.insert("the owner settled while the stream was quiet")
    }

    /// The provider could not observe for a while, past the time the table keeps an exit, and starts no resync after:
    /// nothing happened that it missed.
    mutating func gap() {
        let from = world.time
        world.tick(Double(1 + random.below(90)))
        if let gap = ObservationGap(from: from, to: world.time, reason: .sourceFailed) {
            world.events.append(.gap(gap))
            cases.insert("a gap")
        }
    }

    /// A pid no running process holds: from a small pool most of the time, so that pids are often reused.
    mutating func freePID() -> Int32 {
        let held = Set(running.map(\.pid))
        while true {
            let pid = Int32(2 + (random.chance(80) ? random.below(30) : random.below(400)))
            if !held.contains(pid) {
                if exited.contains(where: { $0.pid == pid }) {
                    cases.insert("pid reused")
                }
                return pid
            }
        }
    }

    mutating func start() {
        let pid = freePID()
        let roll = random.below(100)
        var parent: ProcessKey?
        var program = programs[random.below(programs.count)]
        if roll < 70, !running.isEmpty {
            let chosen = nextToStart()
            parent = chosen
            if let parentProgram = programOf[chosen], random.chance(30) {
                // Seen between fork and exec: still the parent's program.
                program = parentProgram
                cases.insert("child runs its parent's program")
            }
        } else if roll < 80, let gone = exited.last, let time = exitedAt[gone] {
            // A parent that exited before the child was reported, as at one look, or longer ago, as when a provider
            // held the child back: the table may have let it go, and the order of one moment's events does not matter.
            parent = gone
            cases.insert("names an exited parent")
            if world.now - time >= Double(limits.keptAfterExit.components.seconds) {
                cases.insert("names a parent past its time")
            }
        }
        let folder = Self.folders[random.below(Self.folders.count)]
        let key = world.start(
            pid, program, parent: parent, cwd: folder, startedAt: quirkyStart(for: pid), unknownParent: roll >= 95,
            owner: drawOwner()
        )
        running.append(key)
        programOf[key] = program
        folderOf[key] = folder
    }

    mutating func exec(_ key: ProcessKey) {
        var program = programs[random.below(programs.count)]
        if program == programOf[key] {
            program = program == .shell ? .agent : .shell
        }
        if program == .otherAgent || program == .pathAgent, programOf[key] == .agent {
            cases.insert("an agent runs another in its place")
        }
        let folder = random.chance(20) ? "/Users/example/dev/elsewhere" : nil
        changeOwnerWithProgram(of: key)
        world.exec(key, program, cwd: folder)
        programOf[key] = program
    }

    mutating func chdir(_ key: ProcessKey) {
        let folder = Self.folders[random.below(Self.folders.count - 1)] ?? "/"
        guard folderOf[key] != .some(folder) else { return }
        if changeOwnerAlone(of: key) {
            return
        }
        world.chdir(key, folder)
        folderOf[key] = folder
        cases.insert("changed folder")
    }

    mutating func exit(_ key: ProcessKey) {
        if running.contains(where: { world.records[$0]?.parent == .known(key) }) {
            cases.insert("parent exits before its children")
        }
        world.exit(key)
        running.removeAll { $0 == key }
        exited.append(key)
        exitedAt[key] = world.now
    }

    mutating func leafOften() -> ProcessKey {
        let leaves = running.filter { key in !running.contains { world.records[$0]?.parent == .known(key) } }
        if !leaves.isEmpty, random.chance(70) {
            return leaves[random.below(leaves.count)]
        }
        return running[random.below(running.count)]
    }

    mutating func changeRegistry() {
        // Not right after a resync's marker, which resolved the moment under the file before the change: the same
        // world without falling behind would resolve that moment under the new file, which is another stream.
        guard markers.last != events.count - 1 else {
            start()
            return
        }
        if random.chance(70) {
            sequence += 1
        }
        registryChanges[events.count - 1] = EngineRegistry.matcher(sequence: sequence, other: random.chance(50))
        cases.insert("registry changed")
        // Half of the time the moment goes on after the change, which settles nothing.
        if random.chance(50) {
            quiet()
            world.tick()
        } else {
            cases.insert("registry changed inside a moment")
        }
    }

    /// 33 shells in a chain and an agent below them, all at one moment.
    mutating func deepChain(under top: ProcessKey) {
        var parent = top
        for _ in 0 ..< 33 {
            parent = world.start(freePID(), .shell, parent: parent)
            running.append(parent)
            programOf[parent] = .shell
            folderOf[parent] = "/Users/example/dev/acme-api"
        }
        let leaf = world.start(freePID(), .shell, parent: parent)
        world.exec(leaf, .agent)
        running.append(leaf)
        programOf[leaf] = .agent
        folderOf[leaf] = "/Users/example/dev/acme-api"
        cases.insert("33-deep chain")
    }
}

extension SessionStreamHistory {
    /// Now and then, a start that reads as no later than the latest before it: the same microsecond, which two
    /// processes can share, or earlier, as after the wall clock was set back. Never a key the world has had.
    mutating func quirkyStart(for pid: Int32) -> Int64? {
        let roll = quirks.below(100)
        guard roll < 6 else { return nil }
        let shares = roll < 3
        let start = shares ? world.started : max(1, world.started - Int64(1 + quirks.below(5000)))
        let key = ProcessKey(pid: pid, startMicroseconds: EngineWorld.boot + start)
        guard world.records[key] == nil else { return nil }
        cases.insert(shares ? "a start shares the latest start's microsecond" : "a start reads earlier than the latest")
        return start
    }

    /// The events given to the subscriber, with those of each moment shuffled, each process's own events kept in order.
    /// An event stays on its side of a registry change, which may come inside a moment, and in its own stream.
    func permuted(seed: UInt64) -> [ProcessEvent] {
        var generator = SeededGenerator(state: seed)
        guard let opening = events.firstIndex(of: .resynchronized) else { return events }
        var result = Array(events[...opening])
        var segment: [ProcessEvent] = []
        func flush() {
            var queues: [ProcessKey: [ProcessEvent]] = [:]
            var order: [ProcessKey] = []
            for event in segment {
                let key = Self.key(of: event)
                if queues[key] == nil {
                    order.append(key)
                }
                queues[key, default: []].append(event)
            }
            order.shuffle(using: &generator)
            result += order.flatMap { queues[$0] ?? [] }
            segment = []
        }
        for index in events.indices.dropFirst(opening + 1) {
            let event = events[index]
            if let last = segment.last, Self.moment(of: last) != Self.moment(of: event) {
                flush()
            }
            segment.append(event)
            if registryChanges[index] != nil || streamEnds.contains(index) {
                flush()
            }
        }
        flush()
        return result
    }

    static func key(of event: ProcessEvent) -> ProcessKey {
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process): process.key
        case .gap, .resynchronized, .firstPassEnded: EngineWorld.launchd
        }
    }

    static func moment(of event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time
        case let .firstPassEnded(moment): moment
        case .gap, .resynchronized: nil
        }
    }
}

extension SeededGenerator {
    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }
}
