// SPDX-License-Identifier: Apache-2.0

/// Which sources someone is looking at right now: a view that shows them is open, or the menu bar shows their live
/// values. A watched source is read more often.
public struct VitalsAttention: Sendable, Codable, Equatable {
    /// The sources someone is looking at.
    public var watched: Set<MetricSourceID>

    /// Makes an attention from the sources someone is looking at.
    public init(watched: Set<MetricSourceID>) {
        self.watched = watched
    }

    /// Nobody is looking at any source.
    public static let background = VitalsAttention(watched: [])

    /// Whether someone is looking at a source.
    public func isWatched(_ source: MetricSourceID) -> Bool {
        watched.contains(source)
    }
}
