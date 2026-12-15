// SPDX-License-Identifier: Apache-2.0

/// The flow-time identifier's cache: the class of each process's path, keyed by pid and pid version, in a fixed table
/// of 4,096 slots.
///
/// Fixed size: every slot is made with the table, which never grows. Open addressing with linear probing, as
/// `FlowTable`, but nothing is ever removed, so a lookup stops at the first empty slot or after `probeLimit + 1` slots.
/// When every slot within reach of a key's home is held, the entry put there longest ago is replaced, and the caller
/// counts it. A lookup or an insertion touches at most `probeLimit + 1` slots and allocates nothing. Keys are pids and
/// pid versions, held in memory only, never reported.
struct ProcessCache: Sendable {
    private struct Slot: Sendable {
        var key = TokenFacts(pid: 0, pidVersion: 0)
        var value = PathClass(bucket: .other)
        /// When the entry was put here, as a count of insertions: the smallest in reach goes first.
        var stamp: UInt64 = 0
        var used = false
    }

    /// The result of an insertion.
    enum Insertion: Sendable, Equatable {
        case inserted
        /// The key was there already; the cache is unchanged.
        case present
        /// Every slot in reach was held: the oldest of them now holds the new entry.
        case replacedOldest
    }

    let capacity: Int
    let probeLimit: Int
    private let mask: Int
    private let shift: UInt64
    private var slots: [Slot]
    private var insertions: UInt64 = 0
    /// The processes the cache holds now.
    private(set) var held = 0

    /// A cache of 2^`bits` slots. The filter's has 4,096.
    init(bits: Int = 12, probeLimit: Int = 32) {
        let clampedBits = min(max(bits, 2), 20)
        capacity = 1 << clampedBits
        mask = capacity - 1
        shift = UInt64(UInt64.bitWidth - clampedBits)
        self.probeLimit = min(max(probeLimit, 1), capacity - 1)
        slots = Array(repeating: Slot(), count: capacity)
    }

    /// The slot a key would sit in with no collisions.
    private func home(of key: TokenFacts) -> Int {
        let packed = UInt64(UInt32(bitPattern: key.pid)) << 32 | UInt64(UInt32(bitPattern: key.pidVersion))
        let mixed = (packed ^ (packed >> 29)) &* 0xBF58_476D_1CE4_E5B9
        return Int(truncatingIfNeeded: mixed >> shift)
    }

    /// The class cached for a process, if the cache holds it.
    func value(for key: TokenFacts) -> PathClass? {
        let start = home(of: key)
        for step in 0 ... probeLimit {
            let index = (start + step) & mask
            guard slots[index].used else {
                return nil
            }
            if slots[index].key == key {
                return slots[index].value
            }
        }
        return nil
    }

    mutating func insert(_ key: TokenFacts, _ value: PathClass) -> Insertion {
        let start = home(of: key)
        insertions &+= 1
        var oldest = start
        for step in 0 ... probeLimit {
            let index = (start + step) & mask
            if !slots[index].used {
                slots[index] = Slot(key: key, value: value, stamp: insertions, used: true)
                held += 1
                return .inserted
            }
            if slots[index].key == key {
                return .present
            }
            if slots[index].stamp < slots[oldest].stamp {
                oldest = index
            }
        }
        slots[oldest] = Slot(key: key, value: value, stamp: insertions, used: true)
        return .replacedOldest
    }
}
