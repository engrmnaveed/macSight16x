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
                    || table.exitsDroppedAtLimit != plain.dropped
                {
                    mismatches.append("seed \(history.seed), event \(index): the tables differ")
                    break
                }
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
        ]
        for name in cases {
            #expect(reached[name, default: 0] >= 10, "\(name): \(reached[name, default: 0]) of 300")
        }
        print("Process table histories reaching each case, of 300:", reached.sorted { $0.key < $1.key })
    }

    /// The parents a set of records name, other than themselves: what a table's owner holds for them.
    static func parents(of records: [ObservedProcess]) -> Set<ProcessKey> {
        Set(records.compactMap { record in
            guard case let .known(parent) = record.parent, parent != record.key else { return nil }
            return parent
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
