// SPDX-License-Identifier: Apache-2.0

/// The apps with an agent inside (views.md §14.4): a group of their own in the Agents list, always in sight, between
/// the agents and bots and the row for the rest of the apps. Each is an app, with an app's neutral tile, and none is
/// counted among the agents.
public struct AgentsMarkedApps: Sendable, Hashable {
    /// One app of the group.
    public struct App: Sendable, Hashable, Identifiable {
        /// The number its page gave it, which no other app of the group has.
        public let id: UInt64

        /// The app's name.
        public let name: AgentWords

        /// Which agents run in it, and that its own can't be told apart: "Claude Code is running in it."
        public let inside: AgentWords

        /// What it did today, as an entry of the Apps row has it: "At least 2 addresses".
        public let detail: AgentWords

        /// Makes an app.
        public init(id: UInt64, name: AgentWords, inside: AgentWords, detail: AgentWords) {
            self.id = id
            self.name = name
            self.inside = inside
            self.detail = detail
        }
    }

    /// The apps, in the order drawn.
    public let apps: [App]

    /// A line above the apps, in `caption` and `ink-3`, or `nil`: the browsers' line, where one of them is a browser.
    public let note: String?

    /// Makes the group, or gives `nil` for no app, since a group with no row is not drawn. An app whose identity an
    /// earlier one has is left out.
    public init?(_ apps: [App], note: String? = nil) {
        var seen = Set<UInt64>()
        let kept = apps.filter { seen.insert($0.id).inserted }
        guard !kept.isEmpty else { return nil }
        self.apps = kept
        self.note = note
    }
}
