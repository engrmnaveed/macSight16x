// SPDX-License-Identifier: Apache-2.0

/// The flows the filter has allowed and not yet seen close, so that a close report can be matched to its flow.
///
/// Fixed size: every slot is made when the table is, the table never grows, and a flow that finds no room within
/// `probeLimit` slots of its own is counted as `full` and not kept. Open addressing with linear probing; a removal
/// moves later entries back (Knuth's algorithm R), so there are no tombstones and a lookup stops at the first empty
/// slot. An insertion or a lookup touches at most `probeLimit + 1` slots. A removal also walks the entries after the
/// one removed until it finds an empty slot, or one further than `probeLimit` from the hole; it never walks more than
/// the table, and none of this is in `handleNewFlow`, which only inserts.
struct FlowTable: Sendable {
    /// What the table keeps of a flow: small values only. The start is the first field, so that a slot takes 32 bytes
    /// (a test holds it), and the filter's table 2 MiB.
    struct Entry: Sendable, Equatable {
        /// When the filter was asked about the flow, on `uptimeNanoseconds()`: the start of its age at its close, and
        /// of the times in a lab row's flow. In memory only.
        var startNs: UInt64 = 0
        var port: PortClass
        var transport: Transport
        /// The bucket the flow-time cache gave the flow (`FilterState.bucketAtFlowTime`), or `nil` when it did not
        /// know the flow's process then. The data callbacks count a chunk's bytes under it.
        var bucket: PathBucket?
        /// Whether the flow was watched for its first outbound chunk (the first-bytes mode) and that chunk has not
        /// come yet. Taken by the lookup that counts that chunk, so that a flow's first chunk is counted once.
        var firstChunk = false
        /// Whether a verdict of the filter asked the system to report the flow while it is open.
        var asked = false
        /// Whether a statistics report of the flow has come with counts.
        var counted = false
    }

    private struct Slot: Sendable {
        var key = FlowKey(high: 0, low: 0)
        var entry = Entry(port: .none, transport: .other)
        var used = false
    }

    /// The result of an insertion.
    enum Insertion: Sendable, Equatable {
        case inserted
        /// The key was there already; the table is unchanged.
        case duplicate
        /// No room within the probe limit; the flow is not kept.
        case full
    }

    let capacity: Int
    let probeLimit: Int
    private let mask: Int
    private let shift: UInt64
    private var slots: [Slot]
    /// The flows the table holds now.
    private(set) var held = 0
    private(set) var longestProbe = 0

    /// A table of 2^`bits` slots. The filter's has 65,536.
    init(bits: Int = 16, probeLimit: Int = 32) {
        let clampedBits = min(max(bits, 4), 24)
        capacity = 1 << clampedBits
        mask = capacity - 1
        shift = UInt64(UInt64.bitWidth - clampedBits)
        self.probeLimit = min(max(probeLimit, 1), capacity - 1)
        slots = Array(repeating: Slot(), count: capacity)
    }

    /// The memory the slots take, all of it from the table's start.
    var bytes: Int {
        capacity * MemoryLayout<Slot>.stride
    }

    /// The slot a key would sit in with no collisions.
    private func home(of key: FlowKey) -> Int {
        let mixed = (key.high ^ (key.low &* 0x9E37_79B9_7F4A_7C15)) &* 0xBF58_476D_1CE4_E5B9
        return Int(truncatingIfNeeded: mixed >> shift)
    }

    /// How far a slot is from a home, going forward around the table.
    private func distance(from start: Int, to slot: Int) -> Int {
        (slot - start) & mask
    }

    mutating func insert(_ key: FlowKey, _ entry: Entry) -> Insertion {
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
    private func find(_ key: FlowKey) -> Int? {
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

    func contains(_ key: FlowKey) -> Bool {
        find(key) != nil
    }

    /// What the table keeps of a flow it holds, or `nil`. Touches at most `probeLimit + 1` slots and changes nothing.
    func entry(for key: FlowKey) -> Entry? {
        find(key).map { slots[$0].entry }
    }

    /// What the table keeps of a flow it holds, or `nil`, as `entry(for:)` gives it; with `taking`, the flow's
    /// first-chunk mark is then cleared in the table, so that a later lookup finds it cleared. Touches at most
    /// `probeLimit + 1` slots, and writes at most one field of one.
    mutating func entry(for key: FlowKey, takingFirstChunk taking: Bool) -> Entry? {
        guard let index = find(key) else {
            return nil
        }
        let entry = slots[index].entry
        if taking, entry.firstChunk {
            slots[index].entry.firstChunk = false
        }
        return entry
    }

    /// Marks a flow the table holds as one the system was asked to report while it is open. Touches at most
    /// `probeLimit + 1` slots, and writes one field of one.
    mutating func markAsked(_ key: FlowKey) {
        if let index = find(key) {
            slots[index].entry.asked = true
        }
    }

    /// Notes a statistics report of a flow, with counts or without, and gives what the table keeps of the flow after
    /// it, or `nil` when it holds no such flow. The mark that a report came with counts is never taken back. Touches at
    /// most `probeLimit + 1` slots, and writes at most one field of one.
    mutating func noteStatistics(_ key: FlowKey, counted: Bool) -> Entry? {
        guard let index = find(key) else {
            return nil
        }
        if counted {
            slots[index].entry.counted = true
        }
        return slots[index].entry
    }

    /// Removes a flow and gives back what the table kept of it, or `nil` when it held no such flow.
    mutating func remove(_ key: FlowKey) -> Entry? {
        guard var hole = find(key) else {
            return nil
        }
        let removed = slots[hole].entry
        slots[hole].used = false
        held -= 1
        // Move back each later entry of the run that may sit in the hole. An entry further than the probe limit
        // from the hole cannot belong before it, so the walk stops there, or at an empty slot (the hole itself, at
        // worst, after one turn of the table).
        var next = hole
        for _ in 0 ..< capacity {
            next = (next + 1) & mask
            guard slots[next].used, distance(from: hole, to: next) <= probeLimit else {
                break
            }
            let entryHome = home(of: slots[next].key)
            if distance(from: entryHome, to: next) >= distance(from: hole, to: next) {
                slots[hole] = slots[next]
                slots[next].used = false
                hole = next
            }
        }
        return removed
    }
}
