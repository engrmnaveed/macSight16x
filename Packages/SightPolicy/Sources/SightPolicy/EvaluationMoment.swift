// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// When a flow is evaluated, and what has happened since the table was made. The evaluator reads no clock and keeps
/// nothing, so its caller gives it all three.
public struct EvaluationMoment: Sendable, Hashable {
    /// The time, which decides which grants are live.
    public let time: PolicyTime

    /// Grants the person gave that the table does not hold yet, in the order they were given. The first
    /// `waitingGrantsRead` are read.
    public let waitingGrants: [Grant]

    /// Sessions that ended since the table was made. A grant given for a session ends with it (`docs/decisions.md`
    /// #74). With more than `endedSessionsRead` of them, every session counts as ended.
    public let endedSessions: [SessionRoot]

    /// The most waiting grants one evaluation reads, so that its work stays bounded.
    public static let waitingGrantsRead = 64

    /// The most ended sessions one evaluation reads: as many as a table lists. A session that ended since the table was
    /// made was running then, or its start has already asked for a newer table.
    public static let endedSessionsRead = TableSection.sessions.maximumCount

    /// Makes a moment.
    public init(time: PolicyTime, waitingGrants: [Grant] = [], endedSessions: [SessionRoot] = []) {
        self.time = time
        self.waitingGrants = waitingGrants
        self.endedSessions = endedSessions
    }

    /// Whether a session ended, or may have: a list too long to read may name any of them, and a grant only loosens.
    func hasEnded(_ session: SessionRoot) -> Bool {
        endedSessions.count > Self.endedSessionsRead || endedSessions.contains(session)
    }
}
