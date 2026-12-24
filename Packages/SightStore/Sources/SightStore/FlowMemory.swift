// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// What the flow store remembers from one write to the next. It is changed inside a write transaction, or while the
/// database's writer is held, so every write sees what the one before it left.
struct FlowMemory {
    /// The browsers the store was last told of. A far end of an actor they hold is refused. `nil` until it is told, and
    /// until then nothing is written.
    var browsers: BrowserList?

    /// How old the contact history is.
    var history = ContactHistory()

    /// How many connections were stored without where they went, or had it cleared, because the row of their session
    /// does not cover the program their answer named (`FlowStore.farEndsLeftOut`).
    var farEndsLeftOut = 0

    /// Refuses any write before the browsers are known.
    func checkBrowsersNamed() throws(FlowRefusal) {
        guard browsers != nil else { throw .browsersNotNamed }
    }

    /// Takes in what a batch that is about to be committed leaves.
    mutating func take(_ writer: FlowWriter) {
        history = writer.memory.history
        farEndsLeftOut = writer.memory.farEndsLeftOut
    }
}
