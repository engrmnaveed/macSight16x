// SPDX-License-Identifier: Apache-2.0

/// What the Now page's controls do (docs/engineering/views.md §16.4). The views only report a press; the window
/// decides. One that is `nil` draws no control.
public struct NowActions: Sendable {
    /// "See all activity" was pressed: the window goes to Activity.
    let openActivity: (@MainActor () -> Void)?

    /// The button beside the line for the agents with no row was pressed: the window goes to Agents.
    let openAgents: (@MainActor () -> Void)?

    /// Makes the actions.
    public init(openActivity: (@MainActor () -> Void)? = nil, openAgents: (@MainActor () -> Void)? = nil) {
        self.openActivity = openActivity
        self.openAgents = openAgents
    }

    /// Which controls there are, for telling whether the page would be drawn the same.
    var controls: [Bool] {
        [openActivity != nil, openAgents != nil]
    }
}
