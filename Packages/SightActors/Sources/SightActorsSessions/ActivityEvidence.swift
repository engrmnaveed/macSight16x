// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One moment of activity of some kind in a session, on the stream's clock.
///
/// It is a plain value, so that a source that lives in another package can hand it over: the flow pipeline adds
/// connections (M2-07), and CPU follows (M2-15).
public struct ActivityEvidence: Sendable, Hashable, Codable {
    /// What kind of activity it was.
    public let kind: ActivityKind

    /// When it happened, on the stream's clock (the time every provider stamps its events with).
    public let moment: Date

    /// Makes evidence of `kind` at `moment`.
    public init(kind: ActivityKind, moment: Date) {
        self.kind = kind
        self.moment = moment
    }
}
