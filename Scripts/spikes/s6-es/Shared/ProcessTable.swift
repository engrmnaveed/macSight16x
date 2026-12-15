// SPDX-License-Identifier: Apache-2.0

/// One run of a program: the process number and its version, which the system changes at every program start
/// (`ESMessageCore.h`). Held only to match a fork to the end of its child, and to follow a lab tree. It is not a report
/// record, so the schema test refuses it anywhere in a report.
struct ProcessKey: Hashable, Sendable {
    let pid: Int32
    let version: Int32
}

/// The live processes the client has seen start and not yet seen end, so that forks, program starts and ends can be
/// matched, and lab trees followed.
///
/// Fixed size: every slot is made when the table is, the table never grows, and a process that finds no room within
/// `probeLimit` slots of its own is counted by the caller and not kept. Open addressing with linear probing; a removal
/// moves later entries back, so there are no tombstones and a look-up stops at the first empty slot. An insertion or
/// a look-up touches at most `probeLimit + 1` slots; a removal walks on until an empty slot or one further than
/// `probeLimit` from the hole, never more than the table.
struct ProcessTable: Sendable {
    /// The spike's table: 16,384 entries.
    static let standardCapacity = 16384

    /// How the table first saw a process.
    enum Origin: Sendable, Equatable {
        /// Its fork: the client saw it made.
        case fork
        /// A program start in a process the table did not hold: it began before the client, or its fork was missed.
        case programStart
    }

    /// What the table keeps of a process: small values only.
    struct Entry: Sendable, Equatable {
        var origin: Origin
        /// 0 when the process is not part of a lab tree; 1 for a lab tree's root, the first lab program in a line;
        /// `n` for the root's descendants `n - 1` forks down. Stops at 255.
        var labDepth: UInt8 = 0
        /// The children it has forked while part of a lab tree. Stops at 65,535.
        var labChildren: UInt16 = 0
    }

    /// The result of an insertion.
    enum Insertion: Sendable, Equatable {
        case inserted
        /// The key was there already; the table is unchanged.
        case duplicate
        /// No room within the probe limit; the process is not kept.
        case full
    }

    private struct Slot: Sendable {
        var key = ProcessKey(pid: 0, version: 0)
        var entry = Entry(origin: .fork)
        var used = false
    }

    let capacity: Int
    let probeLimit: Int
    private let mask: Int
    private let shift: UInt64
    private var slots: [Slot]
    /// The processes the table holds now.
    private(set) var held = 0
    private(set) var longestProbe = 0

    /// A table of `capacity` slots, rounded to a power of two between 16 and 2^20.
    init(capacity: Int = ProcessTable.standardCapacity, probeLimit: Int = 64) {
        var bits = 4
        while bits < 20, 1 << bits < capacity {
            bits += 1
        }
        self.capacity = 1 << bits
        mask = self.capacity - 1
        shift = UInt64(UInt64.bitWidth - bits)
        self.probeLimit = min(max(probeLimit, 1), self.capacity - 1)
        slots = Array(repeating: Slot(), count: self.capacity)
    }

    /// The slot a key would sit in with no collisions.
    private func home(of key: ProcessKey) -> Int {
        let packed = UInt64(UInt32(bitPattern: key.pid)) << 32 | UInt64(UInt32(bitPattern: key.version))
        let mixed = (packed ^ (packed >> 29)) &* 0xBF58_476D_1CE4_E5B9
        return Int(truncatingIfNeeded: mixed >> shift)
    }

    /// How far a slot is from a home, going forward around the table.
    private func distance(from start: Int, to slot: Int) -> Int {
        (slot - start) & mask
    }

    mutating func insert(_ key: ProcessKey, _ entry: Entry) -> Insertion {
        let start = home(of: key)
        for step in 0 ... probeLimit {
            let index = (start + step) & mask
            if !slots[index].used {
                slots[index] = Slot(key: key, entry: entry, used: true)
                held += 1
                longestProbe = max(longestProbe, step)
                return .inserted
            }
            if slots[index].key == key {
                return .duplicate
            }
        }
        return .full
    }

    /// Where a key sits, if the table holds it.
    private func find(_ key: ProcessKey) -> Int? {
        let start = home(of: key)
        for step in 0 ... probeLimit {
            let index = (start + step) & mask
            guard slots[index].used else {
                return nil
            }
            if slots[index].key == key {
                return index
            }
        }
        return nil
    }

    func entry(for key: ProcessKey) -> Entry? {
        find(key).map { slots[$0].entry }
    }

    /// Replaces what the table keeps of a process it holds. Returns whether it held it.
    @discardableResult
    mutating func replace(_ key: ProcessKey, with entry: Entry) -> Bool {
        guard let index = find(key) else {
            return false
        }
        slots[index].entry = entry
        return true
    }

    /// Removes a process and gives back what the table kept of it, or `nil` when it held no such process.
    mutating func remove(_ key: ProcessKey) -> Entry? {
        guard var hole = find(key) else {
            return nil
        }
        let removed = slots[hole].entry
        slots[hole].used = false
        held -= 1
        // Move back each later entry of the run that may sit in the hole. An entry further than the probe limit from
        // the hole cannot belong before it, so the walk stops there, or at an empty slot.
        var next = hole
        for _ in 0 ..< capacity {
            next = (next + 1) & mask
            guard slots[next].used, distance(from: hole, to: next) <= probeLimit else {
                break
            }
            if distance(from: home(of: slots[next].key), to: next) >= distance(from: hole, to: next) {
                slots[hole] = slots[next]
                slots[next].used = false
                hole = next
            }
        }
        return removed
    }
}
