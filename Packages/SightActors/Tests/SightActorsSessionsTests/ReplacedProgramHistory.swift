// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A made-up process stream, drawn from a seed, for what a registry file used before may have missed: few processes,
/// most of which run several programs one after the other; signatures read after the program was first reported, now
/// and then after another had replaced it; processes the system holds others responsible for; parents and responsible
/// processes that exit and are let go of; resyncs that show only the last of what a process ran; and many changes of
/// file, each of which knows some of the agents.
///
/// `SessionStreamHistory` has the wider streams; this one reaches what they reach seldom or never.
struct ReplacedProgramHistory {
    static let agents: [EngineProgram] = [.agent, .otherAgent, .pathAgent, .bot]
    /// Programs no file knows. The last one is at the agent's path, so a file with a path rule for the agent takes it
    /// for the agent until its signature is read.
    static let tools: [EngineProgram] = [
        .shell, .curl, .node, .tmux, .terminal, .unreadable, .platform("/bin/bash"), .platform("/bin/sh"),
        .atTheAgentsPath,
    ]

    let seed: UInt64
    var random: SeededGenerator
    var world = EngineWorld()
    /// What the subscriber was given.
    var events: [ProcessEvent] = []
    /// What the owner does after the event at each index, in order.
    var steps: [Int: [SessionStreamHistory.OwnerStep]] = [:]
    var limits = SessionEngineLimits()
    var running: [ProcessKey] = []
    var exited: [ProcessKey] = []
    /// The programs whose signature has not been read yet.
    var unread: [ProcessKey: EngineProgram] = [:]
    var synced = 0
    /// The latest moment the subscriber was given.
    var given = EngineWorld.base
    var sequence = 1
    var pid: Int32 = 100

    init(seed: UInt64, steps count: Int = 80) {
        self.seed = seed
        random = SeededGenerator(state: seed ^ 0x5851_F42D_4C95_7F2D)
        limits.keptAfterExit = .seconds(random.chance(50) ? 2 + random.below(10) : 60)
        for _ in 0 ..< 3 {
            start()
        }
        world.events.append(.resynchronized)
        sync()
        for _ in 0 ..< count {
            step()
        }
    }

    mutating func step() {
        if random.chance(8), !steps.keys.contains(events.count - 1) {
            change()
        }
        if random.chance(5) {
            fallBehind()
            return
        }
        if random.chance(60) || events.last == .resynchronized {
            if random.chance(20) {
                steps[events.count - 1, default: []].append(.settle)
            }
            world.tick(Double(1 + random.below(30)) / 10)
        }
        act()
        sync()
    }

    /// One thing the world does.
    mutating func act() {
        let roll = random.below(100)
        if roll < 30 || running.count < 3 {
            start()
        } else if roll < 65 {
            exec(running[random.below(running.count)])
        } else if roll < 80, let key = unread.keys.min(by: { $0.startMicroseconds < $1.startMicroseconds }),
                  let program = unread[key]
        {
            unread[key] = nil
            world.exec(key, program)
        } else {
            exit(running[random.below(running.count)])
        }
    }

    /// Gives the subscriber what the world was given since the last step.
    mutating func sync() {
        guard synced < world.events.count else { return }
        events += world.events[synced...]
        synced = world.events.count
        given = world.time
    }

    mutating func program() -> EngineProgram {
        random.chance(35) ? Self.agents[random.below(Self.agents.count)] : Self.tools[random.below(Self.tools.count)]
    }

    /// The program as the provider reports it at once: now and then its signature is not read yet.
    mutating func report(_ program: EngineProgram) -> (EngineProgram, isUnread: Bool) {
        let isUnread = program.signing.isKnown && random.chance(30)
        return (isUnread ? program.unread : program, isUnread)
    }

    mutating func start() {
        pid += 1
        let roll = random.below(100)
        var parent: ProcessKey?
        if roll < 65, !running.isEmpty {
            parent = running[random.below(running.count)]
        } else if roll < 72, let gone = exited.last {
            parent = gone
        }
        var responsible: ProcessKey?
        if random.chance(35), !running.isEmpty {
            responsible = running[random.below(running.count)]
        }
        let program = program()
        let (reported, isUnread) = report(program)
        let key = world.start(
            pid, reported, parent: parent, unknownParent: roll >= 97, responsible: responsible
        )
        unread[key] = isUnread ? program : nil
        running.append(key)
    }

    mutating func exec(_ key: ProcessKey) {
        let program = program()
        let (reported, isUnread) = report(program)
        guard let record = world.records[key],
              record.executablePath != reported.path || record.signing != reported.signing else { return }
        unread[key] = isUnread ? program : nil
        world.exec(key, reported)
    }

    mutating func exit(_ key: ProcessKey) {
        world.exit(key)
        unread[key] = nil
        running.removeAll { $0 == key }
        exited.append(key)
    }

    /// A new file that knows some of the agents, or one after the other, before or after the owner settles the moment.
    mutating func change() {
        var made: [SessionStreamHistory.OwnerStep] = random.chance(30) ? [.settle] : []
        for _ in 0 ..< (random.chance(15) ? 2 : 1) {
            sequence += 1
            made.append(.change(EngineRegistry.matcher(
                sequence: sequence,
                agent: random.chance(60),
                other: random.chance(60),
                agentPath: random.chance(40)
            )))
        }
        if random.chance(20) {
            made.append(.settle)
        }
        steps[events.count - 1, default: []] += made
        if made.contains(where: \.isSettle) {
            world.tick()
        }
    }

    /// The subscriber falls behind: what the world does at the next moments is lost, and it gets a gap, the world as it
    /// stands then with the final record of most of those it held, and the marker, in their place.
    mutating func fallBehind() {
        let held = running
        let from = given
        for _ in 0 ..< 1 + random.below(3) {
            world.tick(Double(1 + random.below(30)) / 10)
            for _ in 0 ..< 1 + random.below(3) {
                act()
            }
        }
        guard let gap = ObservationGap(from: from, to: world.time, reason: .subscriberFellBehind) else { return }
        events.append(.gap(gap))
        let keys = (Set(running).union(held)).sorted {
            ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid)
        }
        for key in keys {
            guard let record = world.records[key] else { continue }
            if record.exit == nil {
                events.append(.appeared(record))
            } else if random.chance(70) {
                events.append(.exited(record))
            }
        }
        events.append(.resynchronized)
        synced = world.events.count
        given = world.time
    }
}

extension SessionStreamHistory.OwnerStep {
    var isSettle: Bool {
        if case .settle = self {
            true
        } else {
            false
        }
    }
}
