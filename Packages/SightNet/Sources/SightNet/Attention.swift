// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the app wants a provider to look at most closely right now.
public struct Attention: Sendable, Codable, Equatable {
    /// Whether someone is looking at a view that shows connections. A sampling provider looks more often
    /// while this is true.
    public var isWatched: Bool

    /// The processes that matter most, such as the root of each agent session. A sampling provider watches
    /// these for children, to catch the ones that connect and exit between two looks.
    public var focus: Set<ProcessKey>

    /// Makes an attention from whether someone is watching and the processes that matter most.
    public init(isWatched: Bool, focus: Set<ProcessKey>) {
        self.isWatched = isWatched
        self.focus = focus
    }

    /// Nobody is watching and no process matters more than another.
    public static let background = Attention(isWatched: false, focus: [])
}
