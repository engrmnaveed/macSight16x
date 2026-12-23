// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A made-up process stream, drawn from a seed, for the program of a session that the engine keeps no more: roots that
/// run one program of an agent after another, signatures read late, sessions dropped as soon as a few more have ended,
/// processes reported after their parent exited, resyncs, and changes of what the engine recognizes by which one agent
/// is known by another signature, or by none, than before.
///
/// `SessionStreamHistory` has the wider streams; none of its files gives an agent another signature.
struct DroppedSessionHistory {
    /// What the engine's owner does, in order.
    enum Step {
        case event(ProcessEvent)
        case change(ToldRecognizer)
        case settle

        /// The event the subscriber was given, or `nil` for what the owner does of its own.
        var event: ProcessEvent? {
            guard case let .event(event) = self else { return nil }
            return event
        }
    }

    /// The listed agent's two programs, and one of them with no path known; the other agent's, at its path and
    /// elsewhere; two more files at that path, for a rule that goes by it; and two that are no agent.
    static let programs: [EngineProgram] = [
        .helper, .helper, .search, .search,
        EngineProgram(path: .unknown(.notReported), signing: EngineProgram.helper.signing),
        .agent, .agentElsewhere, .atTheAgentsPath, SessionDroppedProgramTests.unsignedThere,
        .shell, .tmux,
    ]

    /// Every file, with nothing said and with the person's word that the helper is an agent, or just an app.
    static let recognizers: [ToldRecognizer] = {
        var made: [ToldRecognizer] = []
        for agentPath in [false, true] {
            for listed in ToldFixture.Signed.allCases {
                let file = ToldFixture.matcher(listed, sequence: made.count + 1, agentPath: agentPath)
                for answers in [[:], [ToldFixture.helper: PersonsAnswer.agent], [ToldFixture.helper: .app]] {
                    made.append(ToldRecognizer(file, answers: answers))
                }
            }
        }
        return made
    }()

    let seed: UInt64
    let first: ToldRecognizer
    private(set) var limits = SessionEngineLimits()
    private(set) var steps: [Step] = []

    private var random: SeededGenerator
    private var world = EngineWorld()
    private var running: [ProcessKey] = []
    private var exited: [ProcessKey] = []
    /// The programs whose signature has not been read yet.
    private var unread: [ProcessKey: EngineProgram] = [:]
    private var synced = 0
    /// The latest moment the subscriber was given.
    private var given = EngineWorld.base

    init(seed: UInt64, steps count: Int = 70) {
        self.seed = seed
        var random = SeededGenerator(state: seed ^ 0x2545_F491_4F6C_DD1D)
        first = Self.recognizers[random.below(Self.recognizers.count)]
        limits.endedSessionLimit = random.below(3)
        limits.exitedLimit = [2, 6, SessionEngineLimits().exitedLimit][random.below(3)]
        self.random = random
        start()
        world.events.append(.resynchronized)
        sync()
        for _ in 0 ..< count {
            step()
        }
    }

    private mutating func step() {
        if random.chance(12) {
            steps.append(.change(Self.recognizers[random.below(Self.recognizers.count)]))
        }
        if random.chance(4) {
            fallBehind()
        } else {
            act()
            sync()
        }
        if random.chance(70) {
            steps.append(.settle)
            world.tick()
        }
    }

    /// One thing the world does.
    private mutating func act() {
        let roll = random.below(100)
        if roll < 28 || running.isEmpty {
            start()
        } else if roll < 62 {
            exec(running[random.below(running.count)])
        } else if roll < 72, let key = unread.keys.min(by: { $0.startMicroseconds < $1.startMicroseconds }) {
            read(key)
        } else {
            exit(running[random.below(running.count)])
        }
    }

    private mutating func start() {
        var parent: ProcessKey?
        let roll = random.below(100)
        if roll < 30, !running.isEmpty {
            parent = running[random.below(running.count)]
        } else if roll < 80, !exited.isEmpty {
            // It started before its parent exited, and is reported only now.
            parent = exited[random.below(exited.count)]
        }
        let (program, reported) = program()
        let key = world.start(Int32(100 + running.count + exited.count), reported, parent: parent)
        unread[key] = program == reported ? nil : program
        running.append(key)
    }

    private mutating func exec(_ key: ProcessKey) {
        let (program, reported) = program()
        guard let record = world.records[key],
              record.executablePath != reported.path || record.signing != reported.signing else { return }
        unread[key] = program == reported ? nil : program
        world.exec(key, reported)
    }

    private mutating func read(_ key: ProcessKey) {
        guard let program = unread.removeValue(forKey: key) else { return }
        world.exec(key, program)
    }

    private mutating func exit(_ key: ProcessKey) {
        if let program = unread.removeValue(forKey: key), random.chance(30) {
            world.records[key]?.signing = program.signing
        }
        world.exit(key)
        running.removeAll { $0 == key }
        exited.append(key)
    }

    /// A program, and how the provider reports it at once: now and then its signature is not read yet.
    private mutating func program() -> (program: EngineProgram, reported: EngineProgram) {
        let program = Self.programs[random.below(Self.programs.count)]
        return (program, program.path.isKnown && random.chance(35) ? program.unread : program)
    }

    /// Gives the subscriber what the world was given since the last step.
    private mutating func sync() {
        guard synced < world.events.count else { return }
        steps += world.events[synced...].map(Step.event)
        synced = world.events.count
        given = world.time
    }

    /// The subscriber falls behind: what the world does at the next moments is lost, and it gets a gap, the world as it
    /// stands then with the final record of most of those it held, and the marker, in their place.
    private mutating func fallBehind() {
        let held = running
        let from = given
        for _ in 0 ..< 1 + random.below(3) {
            world.tick()
            act()
        }
        guard let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) else { return }
        steps.append(.event(.gap(gap)))
        let keys = Set(running).union(held).sorted { $0.startMicroseconds < $1.startMicroseconds }
        for record in keys.compactMap({ world.records[$0] }) {
            if record.exit == nil {
                steps.append(.event(.appeared(record)))
            } else if random.chance(70) {
                steps.append(.event(.exited(record)))
            }
        }
        steps.append(.event(.resynchronized))
        synced = world.events.count
        given = world.time
    }
}
