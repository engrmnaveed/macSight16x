// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What is known of whether a running session is idle.
public enum SessionIdleness: Sendable, Hashable, Codable {
    /// Idle cannot be told. Nothing observed here tells a working agent from a waiting one: processes alone are
    /// covered, and an agent that waits on a model starts nothing. Never read as "idle", or as "working".
    case notCovered

    /// Not idle yet. Nothing of a covered kind has been seen since `quietSince`, for no more than five minutes.
    case notIdle(quietSince: Date)

    /// Idle: nothing of a covered kind has been seen since `since`, for more than five minutes of observed time.
    case idle(since: Date)
}
