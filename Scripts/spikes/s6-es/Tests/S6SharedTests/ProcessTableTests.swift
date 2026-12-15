// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The process table: fixed in size, whatever is put in it, and correct through any mix of insertions and removals.
struct ProcessTableTests {
    private static func key(_ pid: Int32, _ version: Int32 = 1) -> ProcessKey {
        ProcessKey(pid: pid, version: version)
    }

    @Test func `the spike's table holds 16,384 entries, and a size is rounded up to a power of two`() {
        #expect(ProcessTable().capacity == 16384)
        #expect(ProcessTable(capacity: 1000).capacity == 1024)
        #expect(ProcessTable(capacity: 0).capacity == 16)
        #expect(ProcessTable(capacity: .max).capacity == 1 << 20)
    }

    @Test func `a process is kept, found under its number and version only, and removed once`() {
        var table = ProcessTable(capacity: 64)
        let entry = ProcessTable.Entry(origin: .fork, labDepth: 2, labChildren: 3)
        let insertions = [table.insert(Self.key(10), entry), table.insert(Self.key(10), entry)]
        #expect(insertions == [.inserted, .duplicate])
        #expect(table.entry(for: Self.key(10)) == entry)
        #expect(table.entry(for: Self.key(10, 2)) == nil)
        let replaced = [
            table.replace(Self.key(10), with: ProcessTable.Entry(origin: .programStart)),
            table.replace(Self.key(11), with: entry),
        ]
        #expect(replaced == [true, false])
        let removed = [table.remove(Self.key(10)), table.remove(Self.key(10))]
        #expect(removed == [ProcessTable.Entry(origin: .programStart), nil])
        #expect(table.held == 0)
    }

    @Test func `a full table refuses a process and keeps the rest`() {
        var table = ProcessTable(capacity: 16, probeLimit: 15)
        let results = (0 ..< 17).map { table.insert(Self.key($0), ProcessTable.Entry(origin: .fork)) }
        #expect(results.filter { $0 == .inserted }.count == 16)
        #expect(results.last == .full)
        #expect(table.held == 16)
        #expect((0 ..< 16).allSatisfy { table.entry(for: Self.key($0)) != nil })
    }

    @Test func `a long churn of insertions and removals agrees with a dictionary`() {
        var table = ProcessTable(capacity: 256, probeLimit: 64)
        var model: [ProcessKey: ProcessTable.Entry] = [:]
        var generator = SeededGenerator(seed: 0x5EED_5106)
        for step in 0 ..< 20000 {
            let key = Self.key(Int32(generator.next() % 400), Int32(generator.next() % 3))
            let entry = ProcessTable.Entry(origin: .fork, labDepth: UInt8(step % 7))
            if generator.next() % 2 == 0 {
                switch table.insert(key, entry) {
                case .inserted: model[key] = entry
                case .duplicate: #expect(model[key] != nil)
                case .full: #expect(model[key] == nil)
                }
            } else {
                let removed = table.remove(key)
                #expect(removed == model[key])
                model[key] = nil
            }
        }
        #expect(table.held == model.count)
        for (key, entry) in model {
            #expect(table.entry(for: key) == entry)
        }
        #expect(table.longestProbe <= table.probeLimit)
    }
}

/// A small, fixed generator, so that the churn test is the same on every run.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
