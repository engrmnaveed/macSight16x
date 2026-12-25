// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A made-up process stream, drawn from a seed, in which every second program is reported before its signature is read.
/// The reading comes later, or with the final record, or never; meanwhile the program starts others, which start
/// others, run something else in their place, and exit.
///
/// Each stream has a twin (`Step.atOnce`): the same events, at the same moments, with every signature that is ever read
/// known from the program's first record on. What the engine says once nothing above a process is still to be read
/// must not depend on which of the two it was given.
struct LateReadingHistory {
    /// One event, or a settle of the engine's owner, which has none.
    struct Step {
        /// The event as the subscriber was given it, or `nil` for a settle.
        var event: ProcessEvent?
        /// The same event, with every signature known that is read at any time while the program runs.
        var atOnce: ProcessEvent?
        /// Which of its programs the process ran then, counted from one.
        var program = 0
    }

    /// One program of one process.
    struct Run: Hashable {
        var process: ProcessKey
        var program: Int
    }

    /// A program, how the provider reports it at once, and whether what is missing is ever read.
    private struct Drawn {
        let program: EngineProgram
        let reported: EngineProgram
        let isEverRead: Bool

        /// What is still to be read of it, if anything.
        var unread: (program: EngineProgram, isEverRead: Bool)? {
            program == reported ? nil : (program, isEverRead)
        }
    }

    static let programs: [EngineProgram] = [
        .agent, .agent, .agent, .otherAgent, .otherAgent, .bot, .pathAgent, .shell, .shell, .shell, .node, .curl, .tmux,
    ]

    let seed: UInt64
    private(set) var limits = SessionEngineLimits()
    private(set) var steps: [Step] = []
    /// Which process started each, whatever became of either since.
    private(set) var startedBy: [ProcessKey: ProcessKey] = [:]
    /// The signature of each program that was reported without it and read at some time, by its run.
    private(set) var readLate: [Run: Observed<SigningIdentity>] = [:]

    private var random: SeededGenerator
    private var world = EngineWorld()
    private var running: [ProcessKey] = []
    private var exited: [ProcessKey] = []
    /// The programs whose signature has not been read yet, and whether it will ever be, short of an exit.
    private var unread: [ProcessKey: (program: EngineProgram, isEverRead: Bool)] = [:]
    /// Which of its programs each process runs, and when one of them was read late, the last time.
    private var runs: [ProcessKey: Int] = [:]
    private var readAt: [ProcessKey: Date] = [:]
    private var synced = 0
    /// The latest moment the subscriber was given, and whether it is behind.
    private var given = EngineWorld.base
    private var isLost = false
    private var pid: Int32 = 100

    init(seed: UInt64, steps count: Int = 80, hasGaps: Bool = true, hasSmallLimits: Bool = false) {
        self.seed = seed
        random = SeededGenerator(state: seed ^ 0x6C62_272E_07BB_0142)
        if hasSmallLimits {
            limits.exitedLimit = [1, 3, 8][random.below(3)]
            limits.memoryCapacity = [nil, 4, 12][random.below(3)]
            limits.endedSessionLimit = random.below(3)
        }
        open()
        for _ in 0 ..< count {
            if hasGaps, random.chance(2) {
                fallBehind()
            } else {
                act()
                sync()
            }
            endMoment()
        }
        steps.append(Step())
        makeTwin()
    }

    /// The opening. Every second one is what an app meets as it starts: a tree of processes, none of whose signatures
    /// is read yet. They are read one after another from then on, a child's as often before its parent's as after.
    private mutating func open() {
        guard seed.isMultiple(of: 2) else {
            start()
            world.events.append(.resynchronized)
            sync()
            return
        }
        for _ in 0 ..< 6 + random.below(30) {
            start(isRead: false)
        }
        world.events.append(.resynchronized)
        sync()
        while unread.values.contains(where: \.isEverRead) {
            if random.chance(80) {
                read()
            } else {
                act()
            }
            sync()
            endMoment()
        }
    }

    /// Ends the moment under way, or lets more happen at it.
    private mutating func endMoment() {
        if random.chance(65) {
            steps.append(Step())
            world.tick(random.chance(4) ? 70 : 1)
        }
    }

    /// Gives each step the event of the twin. A reading says nothing new there, but it is news of its process, and any
    /// news asks where a process is by then: so in its place the twin is told of another folder.
    private mutating func makeTwin() {
        noteReadings()
        var latest: [ProcessKey: ObservedProcess] = [:]
        var twins: [ProcessKey: ObservedProcess] = [:]
        var folders: [ProcessKey: (real: Observed<ObservedString>, told: Observed<ObservedString>)] = [:]
        for index in steps.indices {
            guard let event = steps[index].event else { continue }
            steps[index].atOnce = event
            guard let record = event.record else { continue }
            var twin = readAtOnce(record, program: steps[index].program)
            let key = record.key
            if let folder = folders[key], folder.real == record.workingDirectory {
                twin.workingDirectory = folder.told
            }
            if let last = latest[key], let lastTwin = twins[key], record.exit == nil,
               Engine.changedSince(last, record), !Engine.changedSince(lastTwin, twin)
            {
                twin.workingDirectory = .known(ObservedString("/Users/example/read/\(index)"))
                folders[key] = (record.workingDirectory, twin.workingDirectory)
            }
            latest[key] = record
            twins[key] = twin
            steps[index].atOnce = event.with(twin)
        }
    }

    /// Notes the signature of each program the subscriber was given with one. Not of a program that its process left at
    /// that very moment: nothing is resolved in the middle of a moment.
    private mutating func noteReadings() {
        var moments: [Run: Date] = [:]
        var left: [Run: Date] = [:]
        for step in steps {
            guard let event = step.event, let record = event.record else { continue }
            let run = Run(process: record.key, program: step.program)
            let moment = Engine.moment(of: event, record)
            left[Run(process: record.key, program: step.program - 1)] = left[
                Run(process: record.key, program: step.program - 1)
            ] ?? moment
            if record.signing.isKnown, readLate[run] == nil {
                readLate[run] = record.signing
                moments[run] = moment
            }
        }
        for (run, moment) in moments where left[run] == moment {
            readLate[run] = nil
        }
    }

    /// What the world does next.
    private mutating func act() {
        let roll = random.below(100)
        switch roll {
        case ..<36: start()
        case ..<48: exec()
        case ..<68: read()
        case ..<80: exit(any(running))
        case ..<92: forkTwice()
        default: change()
        }
    }

    private mutating func any(_ keys: [ProcessKey]) -> ProcessKey? {
        keys.isEmpty ? nil : keys[random.below(keys.count)]
    }

    @discardableResult
    private mutating func start(under given: ProcessKey? = nil, isRead: Bool? = nil) -> ProcessKey {
        // The newest are asked for more often, so that some chains run deep.
        let newest = Array(running.suffix(4))
        let parent = given ?? (random.chance(12) ? nil : random.chance(60) ? any(newest) : any(running))
        let drawn = draw(isRead: isRead)
        pid += 1
        let responsible = random.chance(12) ? any(running) : nil
        let key = world.start(
            pid, drawn.reported, parent: parent, unknownParent: random.chance(4), responsible: responsible
        )
        startedBy[key] = parent
        runs[key] = 1
        unread[key] = drawn.unread
        running.append(key)
        return key
    }

    private mutating func exec() {
        let drawn = draw()
        let reported = drawn.reported
        guard let key = any(running), let record = world.records[key],
              // At the path of a program still to be read, a signature would read as that program's. And at the moment
              // a program is read, the same one run again would be no other for the twin, which knew it before.
              record.executablePath != reported.path
              || record.signing.isKnown && record.signing != reported.signing && readAt[key] != world.time
        else { return }
        runs[key, default: 0] += 1
        unread[key] = drawn.unread
        world.exec(key, reported)
    }

    private mutating func read() {
        let waiting = unread.filter(\.value.isEverRead).keys.sorted { $0.startMicroseconds < $1.startMicroseconds }
        guard let key = any(waiting), let program = unread.removeValue(forKey: key)?.program else { return }
        readAt[key] = world.time
        world.exec(key, program)
    }

    private mutating func exit(_ key: ProcessKey?) {
        guard let key else { return }
        if let program = unread.removeValue(forKey: key)?.program, random.chance(30) {
            world.records[key]?.signing = program.signing
        }
        world.exit(key)
        running.removeAll { $0 == key }
        exited.append(key)
    }

    /// A process starts another that starts a third and exits: at one moment, or at a few.
    private mutating func forkTwice() {
        guard let parent = any(running) else { return }
        let between = start(under: parent)
        perhapsNext()
        start(under: between)
        perhapsNext()
        exit(between)
    }

    /// Another moment, by chance, in the middle of something the world does.
    private mutating func perhapsNext() {
        guard random.chance(50) else { return }
        if !isLost {
            sync()
        }
        world.tick()
    }

    private mutating func change() {
        guard let key = any(running) else { return }
        world.chdir(key, "/Users/example/dev/\(world.events.count)")
    }

    /// The next program to run, reported with its signature or without, by chance if nothing is said of that.
    private mutating func draw(isRead: Bool? = nil) -> Drawn {
        let program = Self.programs[random.below(Self.programs.count)]
        let reported = isRead ?? random.chance(50) ? program : program.unread
        return Drawn(program: program, reported: reported, isEverRead: random.chance(85))
    }

    /// Gives the subscriber what the world was given since the last step.
    private mutating func sync() {
        guard synced < world.events.count else { return }
        steps += world.events[synced...].map(step)
        synced = world.events.count
        given = world.time
    }

    private func step(_ event: ProcessEvent) -> Step {
        Step(event: event, program: event.record.flatMap { runs[$0.key] } ?? 0)
    }

    /// The subscriber falls behind: what the world does at the next moments is lost, and it gets a gap, the world as it
    /// stands then, and the marker, in their place.
    private mutating func fallBehind() {
        let held = running
        let from = given
        isLost = true
        for _ in 0 ..< 1 + random.below(3) {
            world.tick()
            act()
        }
        isLost = false
        guard let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) else { return }
        steps.append(Step(event: .gap(gap)))
        let keys = Set(running).union(held).sorted { $0.startMicroseconds < $1.startMicroseconds }
        for record in keys.compactMap({ world.records[$0] }) {
            if record.exit == nil {
                steps.append(step(.appeared(record)))
            } else if random.chance(70) {
                steps.append(step(.exited(record)))
            }
        }
        steps.append(Step(event: .resynchronized))
        synced = world.events.count
        given = world.time
    }

    private func readAtOnce(_ record: ObservedProcess, program: Int) -> ObservedProcess {
        guard !record.signing.isKnown, let signing = readLate[Run(process: record.key, program: program)] else {
            return record
        }
        var record = record
        record.signing = signing
        return record
    }
}

extension LateReadingHistory {
    /// The step of the settle after which another registry file is read, in a run that has one on the way. The first
    /// file does not know the other agent (`EngineRegistry`).
    var newFileAt: Int {
        let settles = steps.indices.filter { steps[$0].event == nil }
        return settles[Int(seed % UInt64(settles.count))]
    }
}

extension ProcessEvent {
    /// The record of a process event.
    var record: ObservedProcess? {
        switch self {
        case let .appeared(record), let .changed(record), let .exited(record): record
        case .gap, .resynchronized, .firstPassEnded: nil
        }
    }

    /// The same event with another record.
    func with(_ record: ObservedProcess) -> ProcessEvent {
        switch self {
        case .appeared: .appeared(record)
        case .changed: .changed(record)
        case .exited: .exited(record)
        case .gap, .resynchronized, .firstPassEnded: self
        }
    }
}
