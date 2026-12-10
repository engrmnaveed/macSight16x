// SPDX-License-Identifier: Apache-2.0

// One of the words both sides of the provider seam share (docs/engineering/architecture.md §16).
// It is in SightCore because SightNet and SightActors both use it and neither may import the other.

/// What the app wants a provider to look at most closely right now.
///
/// The connection provider and the process provider both take it: with the content filter on, processes are
/// still sampled, and the sampler still needs to know which processes to watch for children.
public struct Attention: Sendable, Codable, Equatable {
    /// Whether someone is looking at a view that shows connections or the processes behind them. A sampling
    /// provider looks more often while this is true.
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

    /// The attention that asks for everything either asks for: watched when either is, with the focus of both. A
    /// provider that serves both seams looks at this, so one caller cannot lower what the other asked for.
    public func combined(with other: Attention) -> Attention {
        Attention(isWatched: isWatched || other.isWatched, focus: focus.union(other.focus))
    }
}
