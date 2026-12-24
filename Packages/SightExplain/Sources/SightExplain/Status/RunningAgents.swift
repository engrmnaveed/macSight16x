// SPDX-License-Identifier: Apache-2.0

/// How many agents and bots run now: sessions going on, each counted once, whether at work or idle.
///
/// The menu bar meter's last row lights a cell for each, and the item's spoken label says both numbers.
public struct RunningAgents: Sendable, Hashable {
    /// The agents' sessions.
    public let agents: Int

    /// The bots' sessions.
    public let bots: Int

    /// Makes the counts. One below zero is taken as none.
    public init(agents: Int, bots: Int) {
        self.agents = max(agents, 0)
        self.bots = max(bots, 0)
    }

    /// Agents and bots together.
    public var total: Int {
        let (sum, overflow) = agents.addingReportingOverflow(bots)
        return overflow ? .max : sum
    }
}
