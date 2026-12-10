// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The resolver's latest answer for a process the session engine holds, and whether an answer of no session is in
/// doubt.
public struct ProcessAnswer: Sendable, Hashable {
    /// The answer when the process was last resolved.
    public let attribution: Attribution

    /// Whether the answer names no session while the attribution memory may have lost sessions: the process may have
    /// been in a session the memory dropped, so "no session" is not known to be true. The answer itself cannot carry
    /// this, so it travels beside it. Never set for an answer that names a session, whose chain says it instead.
    public let mayHaveLostSession: Bool

    /// Makes an answer.
    public init(attribution: Attribution, mayHaveLostSession: Bool) {
        self.attribution = attribution
        self.mayHaveLostSession = mayHaveLostSession
    }
}
