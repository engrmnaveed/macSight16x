// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// What the flow store remembers from one write to the next. It is changed inside a write transaction, or while the
/// database's writer is held, so every write sees what the one before it left.
struct FlowMemory {
    /// The apps and programs the store was last told are browsers. A far end of theirs is refused.
    var browsers: Set<ActorKey> = []

    /// How old the contact history is.
    var history = ContactHistory()

    /// Whether the files must be rebuilt because they may hold a copy of a far end that was cleared (store.md §15.8):
    /// what the database's own mark says, which outlives this one. Only a compaction that ran takes it back.
    var owesCompaction = false

    /// Takes in what a batch that is about to be committed leaves.
    mutating func take(_ writer: FlowWriter) {
        history = writer.memory.history
        if writer.hasCleared {
            owesCompaction = true
        }
    }
}
