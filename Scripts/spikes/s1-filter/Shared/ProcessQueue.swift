// SPDX-License-Identifier: Apache-2.0

/// A process the flow-time cache did not know, as `handleNewFlow` hands it to the background reader: its pid and pid
/// version, which stay in memory and are never reported, and the time. Nothing read from the process.
struct QueuedProcess: Sendable, Equatable {
    var process: TokenFacts
    /// When the flow's `handleNewFlow` began, on `uptimeNanoseconds()`.
    var queuedAt: UInt64

    static let blank = QueuedProcess(process: TokenFacts(pid: 0, pidVersion: 0), queuedAt: 0)
}

/// The queue of processes for the background reader: a fixed number of slots, made once, when the filter starts (the
/// ruling's "small fixed ring"). The hot path adds to one; the reader swaps it whole for its own empty one, as the
/// background pass does the batch, which moves two references and copies no entry.
///
/// Adding writes into a slot made at start and allocates nothing. A full queue takes no more: the caller counts the
/// overflow. The process is then read only if another of its flows found room; if none did, its flows are
/// `notIdentified`.
struct ProcessQueue: Sendable {
    /// The filter's two queues hold 512 entries each.
    static let filterCapacity = 512

    private var entries: [QueuedProcess]
    /// The entries added since the queue was last emptied.
    private(set) var filled = 0

    init(capacity: Int = filterCapacity) {
        entries = Array(repeating: .blank, count: max(1, capacity))
    }

    var capacity: Int {
        entries.count
    }

    /// Adds an entry, or answers `false` when the queue is full.
    mutating func add(_ entry: QueuedProcess) -> Bool {
        guard filled < entries.count else {
            return false
        }
        entries[filled] = entry
        filled += 1
        return true
    }

    /// The entry at a place below `filled`, oldest first.
    func entry(at index: Int) -> QueuedProcess {
        entries[index]
    }

    /// Empties the queue, keeping its slots.
    mutating func empty() {
        filled = 0
    }
}
