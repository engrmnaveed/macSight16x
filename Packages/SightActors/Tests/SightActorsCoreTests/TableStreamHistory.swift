// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

/// A made-up process stream that keeps the contract, drawn from a seed: processes start under running parents,
/// under `launchd` or under parents not known, replace their program and exit, pids go to new processes, the
/// provider loses spans of its own, and the subscriber falls behind and is resynchronized, sometimes twice in a row.
struct TableStreamHistory {
    static let programs: [Program] = [
        .agent, .otherAgent, .curl, .git, .node, .zsh, .posixShell, .terminal, .worker, .editor, .unreadable,
    ]

    let seed: UInt64
    let exitedLimit: Int
    let keptAfterExit: Duration
    var random: SeededGenerator
    var events: [ProcessEvent] = []
    /// Records the table's owner keeps outside the table, said after the event at each index.
    var holds: [Int: [ObservedProcess]] = [:]
    /// Every record the stream made, to draw outside records from.
    var made: [ObservedProcess] = []
    var running: [ProcessKey: ObservedProcess] = [:]
    var exited: [ProcessKey] = []
    var created: [ProcessKey: Int] = [:]
    var now: TimeInterval = 0
    /// The latest moment the stream has reported outside a resync: where a fall behind starts.
    var latestMoment: TimeInterval = 0
    var started: Int64 = 1
    var cases: Set<String> = []
    /// When the stream says that the first pass is over, drawn apart from the rest.
    var firstPass: SeededGenerator
    var isFirstPassTold = false

    init(seed: UInt64) {
        self.seed = seed
        random = SeededGenerator(state: seed)
        firstPass = SeededGenerator(state: seed ^ 0x5DEE_CE66_D1CE_4E5B)
        exitedLimit = random.chance(50) ? 2 + random.below(10) : ProcessTableState.defaultExitedLimit
        keptAfterExit = .seconds(random.chance(50) ? 5 + random.below(30) : 60)
        for _ in 0 ..< 3 + random.below(4) {
            start(at: now)
        }
        // The opening ends with its marker.
        events.append(.resynchronized)
        for _ in 0 ..< 150 {
            step()
            tellFirstPass()
        }
    }

    /// Says that the first pass is over once: last of a look, or for a look with nothing else in it. And again right
    /// after the marker of every resync that follows.
    mutating func tellFirstPass() {
        if isFirstPassTold {
            guard events.last == .resynchronized else { return }
            cases.insert("first pass told again")
        } else {
            guard firstPass.chance(3) else { return }
            isFirstPassTold = true
            if firstPass.chance(50) {
                now += Double(1 + firstPass.below(90))
                latestMoment = now
                cases.insert("first pass told by a look of its own")
            }
        }
        events.append(.firstPassEnded(Self.at(latestMoment)))
    }

    static func at(_ seconds: TimeInterval) -> Date {
        Sample.seen.addingTimeInterval(seconds)
    }

    mutating func step() {
        now += 0.001 + Double(random.below(20000)) / 1000
        if !events.isEmpty, !made.isEmpty, random.chance(10) {
            holds[events.count - 1] = (0 ..< random.below(4)).map { _ in made[random.below(made.count)] }
            cases.insert("parents held outside")
        }
        let roll = random.below(100)
        if roll < 30 || running.isEmpty {
            start(at: now)
        } else if roll < 45 {
            exec(pick(), at: now)
        } else if roll < 70 {
            exit(pickLeafOften(), at: now)
        } else if roll < 82 {
            let reasons: [GapReason] = [.notRunning, .fellBehind, .sourceFailed, .switchedOff]
            let to = now + Double(1 + random.below(400))
            events.append(.gap(ObservationGap(from: Self.at(now), to: Self.at(to), reason: reasons[random.below(4)])!))
            now = to
            latestMoment = to
        } else {
            resync()
        }
    }

    mutating func pick() -> ProcessKey {
        let keys = running.keys.sorted { created[$0]! < created[$1]! }
        return keys[random.below(keys.count)]
    }

    mutating func pickLeafOften() -> ProcessKey {
        let leaves = running.keys.filter { key in !running.values.contains { $0.parent == .known(key) } }
            .sorted { created[$0]! < created[$1]! }
        if !leaves.isEmpty, random.chance(70) {
            return leaves[random.below(leaves.count)]
        }
        return pick()
    }

    /// A pid no running process holds, from a small pool so pids are often reused.
    mutating func freePID(besides taken: Set<Int32> = []) -> Int32? {
        let held = Set(running.keys.map(\.pid)).union(taken)
        for _ in 0 ..< 10 {
            let pid = Int32(2 + random.below(30))
            if !held.contains(pid) {
                return pid
            }
        }
        return nil
    }

    mutating func newProcess(pid: Int32, parent: Observed<ProcessKey>, at time: TimeInterval) -> ObservedProcess {
        started += 1 + Int64(random.below(1000))
        let key = ProcessKey(pid: pid, startMicroseconds: Tree.bootMicroseconds + started)
        let program = Self.programs[random.below(Self.programs.count)]
        let ownedByPerson = random.chance(80)
        created[key] = created.count
        if exited.contains(where: { $0.pid == pid }) {
            cases.insert("pid reused")
        }
        let process = ObservedProcess(
            key: key,
            source: .sampling,
            parent: parent,
            ownerUserID: .known(ownedByPerson ? 501 : 0),
            executablePath: program.path,
            name: program.path.map { ObservedString(($0.untrusted as NSString).lastPathComponent) },
            signing: program.signing,
            workingDirectory: ownedByPerson ? .known(ObservedString("/Volumes/Projects/example")) :
                .unknown(.notCovered),
            responsible: .unknown(.notCovered),
            firstSeen: Self.at(time),
            lastSeen: Self.at(time),
            exit: nil
        )
        made.append(process)
        return process
    }

    mutating func parentForNew(among candidates: [ProcessKey]) -> Observed<ProcessKey> {
        let roll = random.below(100)
        if roll < 65, !candidates.isEmpty {
            return .known(candidates[random.below(candidates.count)])
        }
        if roll < 75, let gone = exited.last {
            cases.insert("names an exited parent")
            return .known(gone)
        }
        return roll < 90 ? .known(Tree.launchd) : .unknown(.notReported)
    }

    mutating func start(at time: TimeInterval) {
        guard let pid = freePID() else { return }
        let candidates = running.keys.sorted { created[$0]! < created[$1]! }
        let process = newProcess(pid: pid, parent: parentForNew(among: candidates), at: time)
        running[process.key] = process
        events.append(.appeared(process))
        latestMoment = time
    }

    mutating func execed(_ process: ObservedProcess, at time: TimeInterval) -> ObservedProcess {
        var changed = process
        let program = Self.programs[random.below(Self.programs.count)]
        changed.executablePath = program.path
        changed.name = program.path.map { ObservedString(($0.untrusted as NSString).lastPathComponent) }
        changed.signing = program.signing
        changed.lastSeen = Self.at(time)
        return changed
    }

    mutating func exec(_ key: ProcessKey, at time: TimeInterval) {
        guard let process = running[key] else { return }
        let changed = execed(process, at: time)
        guard changed.executablePath != process.executablePath || changed.signing != process.signing else { return }
        running[key] = changed
        events.append(.changed(changed))
        latestMoment = time
    }

    mutating func exit(_ key: ProcessKey, at time: TimeInterval) {
        guard var process = running.removeValue(forKey: key) else { return }
        if running.values.contains(where: { $0.parent == .known(key) }) {
            cases.insert("parent exits before its children")
        }
        process.exit = ProcessExit(time: Self.at(time), isExact: false)
        exited.append(key)
        events.append(.exited(process))
        latestMoment = time
    }

    /// A subscriber that falls behind: a gap, perhaps a run voided by a second fall, then a whole resync.
    mutating func resync() {
        var moment = now + Double(1 + random.below(120))
        events.append(
            .gap(ObservationGap(from: Self.at(latestMoment), to: Self.at(moment), reason: .subscriberFellBehind)!)
        )
        if random.chance(25) {
            moment = voidedRun(at: moment)
        }
        let (restated, finals) = decideResync(at: moment)
        running = restated
        var newcomers: [ObservedProcess] = []
        for _ in 0 ..< random.below(4) {
            guard let pid = freePID(besides: Set(newcomers.map(\.key.pid))) else { continue }
            let parents = restated.keys.sorted { created[$0]! < created[$1]! }
            let time = now + Double(random.below(1000)) / 1000 * (moment - now)
            newcomers.append(newProcess(pid: pid, parent: parentForNew(among: parents), at: time))
        }
        for process in newcomers {
            running[process.key] = process
        }
        let run = (Array(restated.values) + Array(finals.values) + newcomers).sorted {
            created[$0.key]! < created[$1.key]!
        }
        for process in run {
            events.append(process.exit == nil ? .appeared(process) : .exited(process))
        }
        events.append(.resynchronized)
        now = moment
        latestMoment = moment
    }

    /// A resync cut short by a second fall behind, and the moment the next one describes.
    mutating func voidedRun(at moment: TimeInterval) -> TimeInterval {
        cases.insert("voided resync")
        for key in running.keys.sorted(by: { created[$0]! < created[$1]! }) where random.chance(50) {
            var again = running[key]!
            again.lastSeen = Self.at(moment)
            events.append(.appeared(again))
        }
        let next = moment + Double(1 + random.below(60))
        events.append(.gap(ObservationGap(from: Self.at(moment), to: Self.at(next), reason: .subscriberFellBehind)!))
        return next
    }

    /// Which held processes a resync reports again, as they stand, and which it ends with a final record. The rest
    /// it leaves out: they exited inside the gap.
    mutating func decideResync(
        at moment: TimeInterval
    ) -> (restated: [ProcessKey: ObservedProcess], finals: [ProcessKey: ObservedProcess]) {
        var restated: [ProcessKey: ObservedProcess] = [:]
        var finals: [ProcessKey: ObservedProcess] = [:]
        for key in running.keys.sorted(by: { created[$0]! < created[$1]! }) {
            let process = running[key]!
            let roll = random.below(100)
            let previous = process.lastSeen.timeIntervalSince(Sample.seen)
            let time = previous + Double(random.below(1000)) / 1000 * (moment - previous)
            if roll < 60 {
                var again = random.chance(30) ? execed(process, at: time) : process
                again.lastSeen = Self.at(time)
                restated[key] = again
            } else if roll < 80 {
                var final = process
                final.exit = ProcessExit(time: Self.at(time), isExact: false)
                finals[key] = final
                exited.append(key)
            } else {
                cases.insert("left out of a resync")
                exited.append(key)
            }
        }
        return (restated, finals)
    }
}
