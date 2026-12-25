// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

@Suite("Process table on random streams")
struct ProcessTableStatePropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 300
    static let histories = seeds.map { TableStreamHistory(seed: $0) }

    @Test func `every generated stream keeps the contract`() {
        var broken: [String] = []
        for history in Self.histories {
            let found = ProcessStreamAudit.violations(
                in: history.events,
                capabilities: .sampling,
                personUserID: 501,
                finished: true
            )
            if let first = found.first {
                broken.append("seed \(history.seed): \(first.rule) at \(first.index)")
            }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `after every event, the table equals the plain rule`() {
        var mismatches: [String] = []
        var reached: [String: Int] = [:]
        for history in Self.histories {
            var table = ProcessTableState(exitedLimit: history.exitedLimit, keptAfterExit: history.keptAfterExit)
            var plain = PlainProcessTable(
                exitedLimit: history.exitedLimit,
                keptAfterExit: Double(history.keptAfterExit.components.seconds)
            )
            var seen: Set<String> = history.cases
            for (index, event) in history.events.enumerated() {
                let before = plain.all
                var released = table.apply(event)
                var expected = plain.apply(event)
                if let outside = history.holds[index] {
                    released += table.hold(Self.parents(of: outside))
                    expected.formUnion(plain.hold(Self.parents(of: outside)))
                }
                if Set(released) != expected || released.count != expected.count {
                    mismatches.append("seed \(history.seed), event \(index): released \(released.count)")
                }
                if table.processes != plain.kept || table.latest != plain.latest
                    || table.exitsDroppedAtLimit != plain.dropped || !plain.agreesOnPasts(with: table)
                {
                    mismatches.append("seed \(history.seed), event \(index): the tables differ")
                    break
                }
                seen.formUnion(Self.programsLeft(in: table))
                if Self.letGoOfParentWithChild(released, records: before) {
                    seen.insert("let go of a parent with its child")
                }
            }
            if table.exitsDroppedAtLimit > 0 {
                seen.insert("over the limit")
            }
            for name in seen {
                reached[name, default: 0] += 1
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
        // Every hard case is reached by a good share of the histories (the counts are printed for the record).
        let cases = [
            "pid reused", "parent exits before its children", "names an exited parent", "voided resync",
            "left out of a resync", "let go of a parent with its child", "over the limit", "parents held outside",
            "a program left", "a program left before an exit", "first pass told again",
            "first pass told by a look of its own",
        ]
        for name in cases {
            #expect(reached[name, default: 0] >= 10, "\(name): \(reached[name, default: 0]) of 300")
        }
        print("Process table histories reaching each case, of 300:", reached.sorted { $0.key < $1.key })
    }

    @Test func `the order of one moment's events changes neither the table nor what it lets go of`() {
        var differences: [String] = []
        var reached: [String: Int] = [:]
        for seed in Self.seeds {
            let moments = MomentStream(seed: seed)
            var inOrder = ProcessTableState(exitedLimit: moments.exitedLimit, keptAfterExit: moments.keptAfterExit)
            var shuffled = inOrder
            var generator = SeededGenerator(state: seed &+ 11)
            for (index, moment) in moments.moments.enumerated() {
                let released = moment.flatMap { inOrder.apply($0) }
                let other = moment.shuffled(using: &generator).flatMap { shuffled.apply($0) }
                if inOrder != shuffled || Set(released) != Set(other) {
                    differences.append("seed \(seed), moment \(index)")
                    break
                }
            }
            if inOrder.exitsDroppedAtLimit > 0 {
                reached["over the limit", default: 0] += 1
            }
            for name in moments.cases {
                reached[name, default: 0] += 1
            }
        }
        #expect(differences.isEmpty, "\(differences.prefix(5))")
        let cases = [
            "a child names a parent past its time", "over the limit", "a child is handed to launchd",
            "a child stops naming a parent past its time", "a process runs another program",
        ]
        for name in cases {
            #expect(reached[name, default: 0] >= 30, "\(name): \(reached[name, default: 0]) of 300")
        }
        print("Process table streams of whole moments reaching each case, of 300:", reached.sorted { $0.key < $1.key })
    }

    /// The parents a set of records name, other than themselves: what a table's owner holds for them.
    static func parents(of records: [ObservedProcess]) -> Set<ProcessKey> {
        Set(records.compactMap { record in
            guard case let .known(parent) = record.parent, parent != record.key else { return nil }
            return parent
        })
    }

    /// The cases of a program left that a table shows.
    static func programsLeft(in table: ProcessTableState) -> Set<String> {
        Set(table.processes.filter { table.past(of: $0.key) != .nothingLeft }.map {
            $0.exit == nil ? "a program left" : "a program left before an exit"
        })
    }

    /// Whether a key let go of names another key let go of in the same step as its parent.
    static func letGoOfParentWithChild(_ released: [ProcessKey], records: [ProcessKey: ObservedProcess]) -> Bool {
        let names = Set(released)
        return released.contains { key in
            guard case let .known(parent) = records[key]?.parent else { return false }
            return parent != key && names.contains(parent)
        }
    }

    @Test func `the resolver gives the same answers on the table as on a snapshot of the plain rule`() {
        var mismatches: [String] = []
        for history in Self.histories {
            var table = ProcessTableState(exitedLimit: history.exitedLimit, keptAfterExit: history.keptAfterExit)
            var plain = PlainProcessTable(
                exitedLimit: history.exitedLimit,
                keptAfterExit: Double(history.keptAfterExit.components.seconds)
            )
            let checkpoints = Set([history.events.count / 3, 2 * history.events.count / 3, history.events.count - 1])
            for (index, event) in history.events.enumerated() {
                table.apply(event)
                _ = plain.apply(event)
                if let outside = history.holds[index] {
                    table.hold(Self.parents(of: outside))
                    _ = plain.hold(Self.parents(of: outside))
                }
                guard checkpoints.contains(index) else { continue }
                let snapshot = ProcessSnapshot(plain.kept)
                let keys = plain.all.keys.sorted { ($0.pid, $0.startMicroseconds) < ($1.pid, $1.startMicroseconds) }
                for key in keys {
                    var onTable = AttributionMemory()
                    var onSnapshot = AttributionMemory()
                    let answer = Fixture.resolver.resolve(key, in: table, memory: &onTable)
                    let expected = Fixture.resolver.resolve(key, in: snapshot, memory: &onSnapshot)
                    if answer != expected || onTable.entries != onSnapshot.entries {
                        mismatches.append("seed \(history.seed), event \(index), pid \(key.pid)")
                    }
                }
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }
}

/// A made-up stream cut into whole moments, each with at most one event per process, so any order of a moment's events
/// keeps each process's own order. Processes start under running parents, under parents that exited long ago (first
/// reported late, as a provider that held them back would), or under nothing, are handed to `launchd` (a `changed`
/// record that names it as their parent, so they stop naming the one before), and exit; the limits are small and the
/// time kept after exit short, so exits go for their time and at the limit while children still name them.
private struct MomentStream {
    static let launchd = ProcessKey(pid: 1, startMicroseconds: 0)

    let exitedLimit: Int
    let keptAfterExit: Duration
    var moments: [[ProcessEvent]] = []
    var cases: Set<String> = []

    init(seed: UInt64) {
        var random = SeededGenerator(state: seed)
        exitedLimit = 2 + random.below(6)
        keptAfterExit = .seconds(3 + random.below(10))
        var running: [ProcessKey: ObservedProcess] = [:]
        var exited: [(key: ProcessKey, at: TimeInterval)] = []
        var now: TimeInterval = 0
        var started: Int64 = 1
        for _ in 0 ..< 40 {
            now += Double(1 + random.below(6))
            var moment: [ProcessEvent] = []
            for key in running.keys.sorted(by: { $0.startMicroseconds < $1.startMicroseconds })
                where random.chance(25)
            {
                guard let process = running.removeValue(forKey: key) else { continue }
                moment.append(.exited(ProcessTableStateTests.gone(process, at: now)))
                exited.append((key, now))
            }
            moment += handToLaunchd(&running, exited: exited, now: now, random: &random)
            for _ in 0 ..< 1 + random.below(4) {
                started += 1 + Int64(random.below(100))
                let key = ProcessTableStateTests.key(Int32(1000 + started % 30000), started: started)
                var parent: ProcessKey?
                let roll = random.below(100)
                if roll < 40, let chosen = running.keys.sorted(by: { $0.startMicroseconds < $1.startMicroseconds })
                    .randomElement(using: &random)
                {
                    parent = chosen
                } else if roll < 80, let gone = exited.randomElement(using: &random) {
                    parent = gone.key
                    if now - gone.at >= Double(keptAfterExit.components.seconds) {
                        cases.insert("a child names a parent past its time")
                    }
                }
                let process = ProcessTableStateTests.running(key, parent: parent, last: now)
                running[key] = process
                moment.append(.appeared(process))
            }
            moments.append(moment)
        }
        runPrograms(seed: seed)
    }

    /// Gives every record a program: the one its process ran at its record before, or, half of the time, another. Drawn
    /// apart from the rest, so that the stream stays as it was drawn.
    private mutating func runPrograms(seed: UInt64) {
        var random = SeededGenerator(state: seed ^ 0x9E37_79B9_7F4A_7C15)
        var runs: [ProcessKey: Int] = [:]
        for moment in moments.indices {
            moments[moment] = moments[moment].map { event in
                func running(_ process: ObservedProcess) -> ObservedProcess {
                    let before = runs[process.key]
                    let now = before == nil || random.chance(50) ? random.below(3) : before ?? 0
                    if let before, before != now {
                        cases.insert("a process runs another program")
                    }
                    runs[process.key] = now
                    var process = process
                    process.executablePath = .known(ObservedString("/opt/example/bin/tool-\(now)"))
                    return process
                }
                return switch event {
                case let .appeared(process): .appeared(running(process))
                case let .changed(process): .changed(running(process))
                case let .exited(process): .exited(running(process))
                case .gap, .resynchronized, .firstPassEnded: event
                }
            }
        }
    }

    /// Hands some running processes to `launchd`, and returns their changed records.
    mutating func handToLaunchd(
        _ running: inout [ProcessKey: ObservedProcess],
        exited: [(key: ProcessKey, at: TimeInterval)],
        now: TimeInterval,
        random: inout SeededGenerator
    ) -> [ProcessEvent] {
        var changed: [ProcessEvent] = []
        for key in running.keys.sorted(by: { $0.startMicroseconds < $1.startMicroseconds }) {
            guard let process = running[key], case let .known(parent) = process.parent, parent != Self.launchd,
                  random.chance(20)
            else { continue }
            if let gone = exited.first(where: { $0.key == parent }),
               now - gone.at >= Double(keptAfterExit.components.seconds)
            {
                cases.insert("a child stops naming a parent past its time")
            }
            let handed = ProcessTableStateTests.running(key, parent: Self.launchd, last: now)
            running[key] = handed
            changed.append(.changed(handed))
            cases.insert("a child is handed to launchd")
        }
        return changed
    }
}
