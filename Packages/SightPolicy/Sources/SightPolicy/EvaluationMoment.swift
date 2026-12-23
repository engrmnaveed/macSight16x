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

    /// Sessions that ended and that the table may still hold grants for. A grant given for a session ends with it
    /// (`docs/decisions.md` #74).
    public let endedSessions: [SessionRoot]

    /// The most waiting grants one evaluation reads, so that its work stays bounded.
    public static let waitingGrantsRead = 64

    /// Makes a moment.
    public init(time: PolicyTime, waitingGrants: [Grant] = [], endedSessions: [SessionRoot] = []) {
        self.time = time
        self.waitingGrants = waitingGrants
        self.endedSessions = endedSessions
    }
}
