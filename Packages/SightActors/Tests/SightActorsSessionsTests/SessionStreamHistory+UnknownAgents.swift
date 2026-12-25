// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// The streams about agents that no registry file knows yet, which run below programs still to be read. A new file
/// makes them known, some of them only once they have exited, and the programs above are read after that. The other
/// streams come to each of these alone, and hardly ever to all of them in one family of processes.
extension SessionStreamHistory {
    /// The stream of a seed: a short one of those read late, and in it some such families, one after the other. The
    /// memory lets go of nothing, since the model says less once it does. In every second stream the table has room for
    /// few that have exited, so that it lets go of some whose children are still to be placed.
    init(unknownAgents seed: UInt64) {
        self.init(seed: seed, steps: 10, secondOpenings: false, areReadLate: true)
        limits.memoryCapacity = nil
        limits.exitedLimit = random.chance(50) ? 1 + random.below(4) : SessionEngineLimits().exitedLimit
        for _ in 0 ..< 8 {
            family()
            for _ in 0 ..< 3 {
                step()
                sync()
            }
        }
    }

    /// One family of processes, from before the file knows the agent in it until all its programs are read.
    private mutating func family() {
        change(knowsOther: false)
        var members = [begin(Self.outer[random.below(Self.outer.count)].unread, under: nil)]
        for _ in 0 ..< 6 + random.below(8) {
            goOn(&members)
        }
        change(knowsOther: true)
        for _ in 0 ..< 3 + random.below(6) {
            startBelowExited(&members)
            goOn(&members)
        }
        while let unread = members.filter({ Self.read(programOf[$0]) != nil }).randomElement(using: &random) {
            read(unread)
            if random.chance(30) {
                goOn(&members)
            }
        }
    }

    /// The programs that are read only later. The agent no file knows is the rarest: the two are then of one session,
    /// where the other programs leave them in two.
    private static let outer: [EngineProgram] = [.agent, .agent, .bot, .bot, .otherAgent]

    /// What a program still to be read is, or `nil` for any other.
    private static func read(_ program: EngineProgram?) -> EngineProgram? {
        outer.first { $0.unread == program }
    }

    /// What happens next in the family: one of them starts another, or a shell comes to run a program still to be
    /// read, or one exits, the agent no file knows more often than others, or one is read.
    private mutating func goOn(_ members: inout [ProcessKey]) {
        let here = members.filter(running.contains)
        let roll = random.below(100)
        if roll < 55 || here.isEmpty {
            // The newest more often, so that the family grows deep.
            let parents = here.isEmpty ? members : Array(here.suffix(random.chance(60) ? 2 : here.count))
            let programs: [EngineProgram] = [
                .otherAgent, .otherAgent, .otherAgent.unread, .shell, .shell, .curl, .curl,
                Self.outer[random.below(Self.outer.count)].unread,
            ]
            members.append(begin(programs[random.below(programs.count)], under: parents[random.below(parents.count)]))
        } else if roll < 70, let shell = here.filter({ programOf[$0] == .shell }).randomElement(using: &random) {
            run(Self.outer[random.below(Self.outer.count)].unread, in: shell)
        } else if roll < 90 {
            let agents = here.filter { programOf[$0] == .otherAgent }
            exit((agents.isEmpty || random.chance(30) ? here : agents)[0])
        } else if let unread = here.filter({ Self.read(programOf[$0]) != nil }).randomElement(using: &random) {
            read(unread)
        }
        endOfStep()
    }

    /// Every second time, one that the agent started before it exited is told only now, or starts another now.
    private mutating func startBelowExited(_ members: inout [ProcessKey]) {
        let agents = members.filter { programOf[$0] == .otherAgent && !running.contains($0) }
        guard random.chance(50), let agent = agents.randomElement(using: &random) else { return }
        members.append(begin(random.chance(50) ? .curl : .shell, under: agent))
        endOfStep()
    }

    private mutating func read(_ key: ProcessKey) {
        if let program = Self.read(programOf[key]), running.contains(key) {
            run(program, in: key)
            endOfStep()
        } else {
            programOf[key] = nil
        }
    }

    private mutating func run(_ program: EngineProgram, in key: ProcessKey) {
        world.exec(key, program)
        programOf[key] = program
    }

    private mutating func begin(_ program: EngineProgram, under parent: ProcessKey?) -> ProcessKey {
        let folder = Self.folders[0]
        let key = world.start(freePID(), program, parent: parent, cwd: folder)
        running.append(key)
        programOf[key] = program
        folderOf[key] = folder
        return key
    }

    /// Gives the subscriber what the world was given, and most often ends the moment.
    private mutating func endOfStep() {
        sync()
        if mustTick || random.chance(75) {
            quiet()
            world.tick()
            mustTick = false
        }
    }

    /// Changes the file, not right after a resync's marker (`changeRegistry`).
    private mutating func change(knowsOther: Bool) {
        if mustTick || markers.last == events.count - 1 {
            mustTick = true
            endOfStep()
            _ = begin(.curl, under: nil)
            endOfStep()
        }
        sequence += 1
        registryChanges[events.count - 1] = EngineRegistry.matcher(sequence: sequence, other: knowsOther)
        if random.chance(70) {
            quiet()
            world.tick()
        }
    }
}
