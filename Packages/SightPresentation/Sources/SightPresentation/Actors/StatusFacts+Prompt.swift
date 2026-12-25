// SPDX-License-Identifier: Apache-2.0

import SightExplain

extension StatusFacts.Holds {
    /// What a header says waits for the person while the hold prompt's window stands, or `nil` while it does not: so
    /// that neither Glance nor the Now page ever says that all is quiet beside it.
    ///
    /// The queue behind the prompt can hold more than one, and knows whose they are and when only a notice is left in
    /// the window. It tells none of it yet, so one thing is said for as long as the window stands, until the piece that
    /// puts the card in Glance (A4) reads the queue.
    static func whilePromptStands(_ stands: Bool) -> StatusFacts.Holds? {
        stands ? try? StatusFacts.Holds(count: 1, first: nil) : nil
    }
}
