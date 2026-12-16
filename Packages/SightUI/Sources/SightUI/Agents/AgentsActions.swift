// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the Agents list can do, each a callback the window gives or leaves out. A control whose callback is not given
/// is not drawn, and no gap is left in its place: a control with nothing to do is not shown (views.md §3, §14.4; the
/// lead's rulings Q12 to Q16 on M2-12). With none given the list is a page to read.
public struct AgentsActions: Sendable {
    /// Opens an agent's or a bot's session (B7). With it a row of an agent or a bot is a button; with none it is not.
    public var open: (@MainActor (AgentRow.Identity) -> Void)?

    /// Pauses an agent's or a bot's network (SCP-9, M3). Draws a "Pause" button on its rows.
    public var pause: (@MainActor (AgentRow.Identity) -> Void)?

    /// Asks the person what a possible agent is (C5). Draws "Tell Sight what this is" on its row.
    public var classify: (@MainActor (AgentRow.Identity) -> Void)?

    /// Clears the filter in force on the crowded form. Draws the clear button in its field.
    public var clearFilter: (@MainActor () -> Void)?

    /// Turns on what Agents needs, from the Unavailable card. Draws "Turn on" on it.
    public var turnOn: (@MainActor () -> Void)?

    /// Makes the callbacks; those left out are not drawn.
    public init(
        open: (@MainActor (AgentRow.Identity) -> Void)? = nil,
        pause: (@MainActor (AgentRow.Identity) -> Void)? = nil,
        classify: (@MainActor (AgentRow.Identity) -> Void)? = nil,
        clearFilter: (@MainActor () -> Void)? = nil,
        turnOn: (@MainActor () -> Void)? = nil
    ) {
        self.open = open
        self.pause = pause
        self.classify = classify
        self.clearFilter = clearFilter
        self.turnOn = turnOn
    }

    /// No callback at all: nothing to press.
    public static let none = AgentsActions()
}
