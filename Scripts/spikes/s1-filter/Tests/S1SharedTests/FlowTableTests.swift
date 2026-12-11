// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The flow table is fixed in size, counts what does not fit, and agrees with a plain set under any mix of work.
struct FlowTableTests {
    private static let entry = FlowTable.Entry(port: .https, transport: .tcp)

    @Test func `the filter's table has 65,536 slots and never grows`() {
        var table = FlowTable()
        #expect(table.capacity == 65536)
        var generator = SeededGenerator(seed: 7)
        var full = 0
        for _ in 0 ..< 200_000 where table.insert(
            FlowKey(high: generator.next(), low: generator.next()), Self.entry
        ) == .full {
            full += 1
        }
        #expect(table.capacity == 65536)
        #expect(table.held <= table.capacity)
        #expect(table.held + full == 200_000)
        #expect(table.longestProbe <= table.probeLimit)
    }

    @Test func `a key already there is a duplicate and changes nothing`() {
        var table = FlowTable(bits: 8)
        let key = FlowKey(high: 1, low: 2)
        let first = table.insert(key, Self.entry)
        let second = table.insert(key, FlowTable.Entry(port: .dns, transport: .udp))
        #expect(first == .inserted)
        #expect(second == .duplicate)
        #expect(table.held == 1)
        let removed = table.remove(key)
        let removedAgain = table.remove(key)
        #expect(removed == Self.entry)
        #expect(removedAgain == nil)
        #expect(table.held == 0)
    }

    @Test(arguments: [UInt64(11), 12, 13, 14])
    func `inserts and removals agree with a set, at any load`(seed: UInt64) {
        var model = TableAgainstSet(table: FlowTable(bits: 8, probeLimit: 8))
        var generator = SeededGenerator(seed: seed)
        // Keys from a small pool, so that removals often hit, and the table fills and empties many times.
        let pool = (0 ..< 600).map { _ in FlowKey(high: generator.next(), low: generator.next()) }
        var mismatches: [String] = []
        for step in 0 ..< 40000 where mismatches.count < 5 {
            let key = pool[Int(generator.next() % UInt64(pool.count))]
            let entry = FlowTable.Entry(port: step.isMultiple(of: 2) ? .https : .dns, transport: .tcp)
            let mismatch = generator.next() % 3 == 0 ? model.remove(key) : model.insert(key, entry)
            if let mismatch {
                mismatches.append("\(mismatch) at step \(step)")
            }
        }
        for key in pool where model.table.contains(key) != (model.reference[key] != nil) {
            mismatches.append("contains disagrees")
        }
        #expect(mismatches.isEmpty, "seed \(seed): \(mismatches)")
        #expect(model.table.capacity == 256)
    }

    @Test func `a flow that finds no room is refused and not kept`() {
        var table = FlowTable(bits: 4, probeLimit: 15)
        var generator = SeededGenerator(seed: 3)
        var keys: [FlowKey] = []
        var outcomes: [FlowTable.Insertion] = []
        for _ in 0 ..< 16 {
            let key = FlowKey(high: generator.next(), low: generator.next())
            outcomes.append(table.insert(key, Self.entry))
            keys.append(key)
        }
        #expect(outcomes.allSatisfy { $0 == .inserted })
        let extra = FlowKey(high: generator.next(), low: generator.next())
        let outcome = table.insert(extra, Self.entry)
        #expect(outcome == .full)
        #expect(!table.contains(extra))
        #expect(table.held == 16)
        #expect(keys.allSatisfy { table.contains($0) })
    }
}

/// The table and a plain dictionary, given the same work. Each step answers what they disagreed on, if anything.
private struct TableAgainstSet {
    var table: FlowTable
    var reference: [FlowKey: FlowTable.Entry] = [:]

    mutating func remove(_ key: FlowKey) -> String? {
        let held = reference[key]
        reference[key] = nil
        return table.remove(key) == held ? agreeOnSize() : "remove"
    }

    mutating func insert(_ key: FlowKey, _ entry: FlowTable.Entry) -> String? {
        let held = reference[key] != nil
        switch table.insert(key, entry) {
        case .inserted:
            reference[key] = entry
            return held ? "inserted a key it held" : agreeOnSize()
        case .duplicate:
            return held ? agreeOnSize() : "called a new key a duplicate"
        case .full:
            return held ? "called a held key full" : agreeOnSize()
        }
    }

    private func agreeOnSize() -> String? {
        table.held == reference.count ? nil : "sizes differ"
    }
}
