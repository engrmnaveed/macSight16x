// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// What the flow store remembers from one write to the next. It is changed inside a write transaction, or while the
/// database's writer is held, so every write sees what the one before it left.
struct FlowMemory {
    /// The apps and programs the store was last told are browsers, whose far ends are refused; `nil` until it is told,
    /// and until then nothing is written.
    var browsers: Set<ActorKey>?

    /// How old the contact history is.
    var history = ContactHistory()

    /// Whether the files must be rebuilt because they may hold a copy of a far end that was cleared (store.md §15.8):
    /// what the database's own mark says, which outlives this one. Only a compaction that ran takes it back.
    var owesCompaction = false

    /// Refuses any write before the browsers are known.
    func checkBrowsersNamed() throws(FlowRefusal) {
        guard browsers != nil else { throw .browsersNotNamed }
    }

    /// Takes in what a batch that is about to be committed leaves.
    mutating func take(_ writer: FlowWriter) {
        history = writer.memory.history
        if writer.hasCleared {
            owesCompaction = true
        }
    }
}
