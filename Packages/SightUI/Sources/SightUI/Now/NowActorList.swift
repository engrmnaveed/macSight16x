// SPDX-License-Identifier: Apache-2.0

/// The agents and bots that run, as the card of the Now page lists them (B1): up to four rows, then one line for the
/// rest.
public struct NowActorList: Sendable, Hashable {
    /// The most rows the card draws, as in Glance.
    public static let maximumRows = 4

    /// What stands over the rows.
    public let heading: NowActorsHeading

    /// The rows, in the caller's order.
    public let rows: [NowActorRow]

    /// The line for those with no row, "5 more agents and 3 bots", or `nil`. It names nobody.
    public let more: String?

    /// Makes the list. A row whose identity an earlier one has is left out, and only the first four are kept: `more`
    /// counts the rest. The heading is always said: which one is true depends on the day, and a look cannot see that
    /// an agent works.
    public init(heading: NowActorsHeading, rows: [NowActorRow], more: String? = nil) {
        var known: Set<AgentRow.Identity> = []
        self.heading = heading
        self.rows = Array(rows.filter { known.insert($0.id).inserted }.prefix(Self.maximumRows))
        self.more = more
    }

    /// Whether there is no card to draw.
    var isEmpty: Bool {
        rows.isEmpty && more == nil
    }
}
