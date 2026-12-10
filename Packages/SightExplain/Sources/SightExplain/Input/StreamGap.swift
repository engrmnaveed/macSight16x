// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A stretch of time in which a stream could not observe, and which stream it was (plan for M2-10, part 5).
///
/// Records may have been missed between its two times, so nothing that was quiet then is said to have been: a line that
/// would say "nothing new" says so only when no gap lies since. It is not `Codable`: it is made again from the
/// providers' events.
public struct StreamGap: Sendable, Equatable {
    /// The stream that could not observe.
    public let stream: StreamKind

    /// When it stopped, when it was observing again, and why.
    public let gap: ObservationGap

    /// Makes the gap of a stream.
    public init(stream: StreamKind, gap: ObservationGap) {
        self.stream = stream
        self.gap = gap
    }
}
