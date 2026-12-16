// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A made-up process stream for the session engine, drawn from a seed, that keeps the contract of a provider with
/// exact times: agents start under terminals, shells and each other, children start still running their parent's
/// program, processes run other agents and path-rule files in their place, change folder and exit, pids go to new
/// processes, parents exit before their children, the registry changes, a 33-deep chain appears at one moment, the
/// provider stops observing for a while with no resync after, the subscriber falls behind and gets a resync, and the
/// owner settles between moments when the stream goes quiet.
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
    static let folders: [String?] = [
        "/Users/example/dev/acme-api", "/Users/example/dev/storefront", "/Users/example", "/", "/tmp/scratch", nil,
    ]

    let seed: UInt64
    var random: SeededGenerator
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
    var sequence = 1
    var limits = SessionEngineLimits()
    var cases: Set<String> = []

    init(seed: UInt64, steps: Int = 150) {
        self.seed = seed
        random = SeededGenerator(state: seed)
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
            exec(running[random.below(running.count)])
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
        let moment: Date? = if case let .gap(gap) = event { gap.to } else { Self.moment(of: event) }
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

    /// The subscriber falls behind: what the provider sends at the next moment is lost. In its place come a gap from the
    /// last moment it was given, a resync of every process running at that moment as it stands and of the final record
    /// of each it held that exited (some left out, as over the limit), and the marker. Sometimes a resync is voided
    /// part-way by falling behind again before the world moves. The same world without falling behind gets the lost
    /// moment's events: one moment, so that what it shows is what a resync can tell.
    mutating func fallBehind() {
        guard let given = deliveredLatest else { return }
        let held = Set(running)
        let heldRecords = world.records.filter { held.contains($0.key) }
        var from = given
        world.tick(Double(1 + random.below(30)) / 10)
        if random.chance(20), let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) {
            // A resync voided part-way: it restates some of the world as it stands, unchanged so far.
            let partial = resync(held: held, leavingOut: [])
            events.append(.gap(gap))
            events += partial.prefix(random.below(partial.count + 1))
            from = gap.to
            world.tick(Double(1 + random.below(30)) / 10)
            cases.insert("a resync voided by falling behind again")
        }
        var touched: Set<ProcessKey> = []
        let lostFrom = world.events.count
        for _ in 0 ..< 1 + random.below(6) {
            lostStep(held: held, touched: &touched)
        }
        // At least one event, so that the clock of the same world without falling behind reaches the lost moment too.
        if world.events.count == lostFrom {
            start()
        }
        guard let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) else { return }
        // A final record left out, as over the resync's limit: unless a process running now holds its pid, or it
        // changed before it exited, which only its final record could tell.
        let pidsHeld = Set(running.map(\.pid))
        let leftOut = Set(held.filter { key in
            guard let before = heldRecords[key], var after = world.records[key], after.exit != nil else { return false }
            after.exit = nil
            after.lastSeen = before.lastSeen
            return after == before && !pidsHeld.contains(key.pid) && random.chance(30)
        })
        if !leftOut.isEmpty {
            cases.insert("a resync left out an exit")
        }
        events.append(.gap(gap))
        events += resync(held: held, leavingOut: leftOut)
        events.append(.resynchronized)
        liveIndex[events.count - 1] = world.events.count - 1
        markers.append(events.count - 1)
        synced = world.events.count
        deliveredLatest = world.time
        mustTick = true
        cases.insert("a resync")
    }

    /// One thing the world does at the lost moment: a start that stays running, a change of program or folder, or the
    /// exit of a process the subscriber held. Nothing both starts and exits there, and a process the subscriber held
    /// changes once at most, which no resync could tell from no change: one that ran another program and came back to
    /// its own.
    mutating func lostStep(held: Set<ProcessKey>, touched: inout Set<ProcessKey>) {
        let roll = random.below(100)
        let free = running.filter { !touched.contains($0) }
        let exitable = free.filter { held.contains($0) }
        if roll < 35 || free.isEmpty {
            start()
            return
        }
        let chosen = free[random.below(free.count)]
        if roll < 60 {
            exec(chosen)
        } else if roll < 70 {
            chdir(chosen)
        } else if !exitable.isEmpty {
            let leaving = exitable[random.below(exitable.count)]
            exit(leaving)
            touched.insert(leaving)
            return
        }
        if held.contains(chosen) {
            touched.insert(chosen)
        }
    }

    /// The resync of the world as it stands: every process running, and the final record of each the subscriber held
    /// that has exited since, unless left out; exits and reports together, in ancestor order.
    func resync(held: Set<ProcessKey>, leavingOut leftOut: Set<ProcessKey>) -> [ProcessEvent] {
        let keys = world.records.keys.sorted { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }
        return keys.compactMap { key -> ProcessEvent? in
            guard let record = world.records[key] else { return nil }
            if record.exit == nil {
                return .appeared(record)
            }
            return held.contains(key) && !leftOut.contains(key) ? .exited(record) : nil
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
        var program = Self.programs[random.below(Self.programs.count)]
        if roll < 70, !running.isEmpty {
            let chosen = running[random.below(running.count)]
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
        let key = world.start(pid, program, parent: parent, cwd: folder, unknownParent: roll >= 95)
        running.append(key)
        programOf[key] = program
        folderOf[key] = folder
    }

    mutating func exec(_ key: ProcessKey) {
        var program = Self.programs[random.below(Self.programs.count)]
        if program == programOf[key] {
            program = program == .shell ? .agent : .shell
        }
        if program == .otherAgent || program == .pathAgent, programOf[key] == .agent {
            cases.insert("an agent runs another in its place")
        }
        let folder = random.chance(20) ? "/Users/example/dev/elsewhere" : nil
        world.exec(key, program, cwd: folder)
        programOf[key] = program
    }

    mutating func chdir(_ key: ProcessKey) {
        let folder = Self.folders[random.below(Self.folders.count - 1)] ?? "/"
        guard folderOf[key] != .some(folder) else { return }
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

    /// What the owner does after an event, in order: a settle while the stream is quiet, and a change of registry file.
    enum OwnerStep {
        case settle
        case change(AgentMatcher)
    }

    /// What the owner does after the event at `index` of `events`, in order.
    func ownerSteps(after index: Int) -> [OwnerStep] {
        var steps: [OwnerStep] = []
        if quietSettles[index] == .beforeTheChange {
            steps.append(.settle)
        }
        if let change = registryChanges[index] {
            steps.append(.change(change))
        }
        if quietSettles[index] == .afterTheChange {
            steps.append(.settle)
        }
        return steps
    }

    /// What the owner does after the event at `index` of `world.events`, the stream without falling behind: what it
    /// does after the same event given to the subscriber, or after the marker of the resync that stands for it.
    func liveOwnerSteps() -> [Int: [OwnerStep]] {
        var steps: [Int: [OwnerStep]] = [:]
        for (index, live) in liveIndex {
            let after = ownerSteps(after: index)
            if !after.isEmpty {
                steps[live] = after
            }
        }
        return steps
    }

    /// The events given to the subscriber, with those of each moment shuffled, each process's own events kept in order.
    /// An event stays on its side of a registry change, which may come inside a moment.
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
            if registryChanges[index] != nil {
                flush()
            }
        }
        flush()
        return result
    }

    static func key(of event: ProcessEvent) -> ProcessKey {
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process): process.key
        case .gap, .resynchronized: EngineWorld.launchd
        }
    }

    static func moment(of event: ProcessEvent) -> Date? {
        switch event {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time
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
