// SPDX-License-Identifier: Apache-2.0

/// What else is online, under Glance's agents (A3 §4): one line, and the programs it opens to.
public struct GlanceOnline: Sendable, Hashable {
    /// One program of the list: its name, and what tells it apart.
    public struct Program: Sendable, Hashable {
        /// What it is called.
        public let name: AgentWords

        /// "Another account on this Mac", or `nil`.
        public let detail: String?

        /// Whether it is an app with an agent inside, which has the mark beside its name.
        public let hasAgentInside: Bool

        /// Makes a program.
        public init(name: AgentWords, detail: String? = nil, hasAgentInside: Bool = false) {
            self.name = name
            self.detail = detail
            self.hasAgentInside = hasAgentInside
        }
    }

    /// "5 apps and macOS are also online."
    public let line: String

    /// The programs the line counts, in the caller's order. With none the line does not open: macOS alone is online,
    /// and the line has named it.
    public let programs: [Program]

    /// The line under a list that is cut, "12 more.", or `nil`.
    public let more: String?

    /// Makes the line and what it opens to.
    public init(line: String, programs: [Program] = [], more: String? = nil) {
        self.line = line
        self.programs = programs
        self.more = more
    }
}
