// SPDX-License-Identifier: Apache-2.0

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    extension AgentsSamples {
        /// Why an agent that Sight treats as a browser counts connections and no places, as the row says it.
        static let browserWhy = AgentWords(
            text: "Sight treats Example Browser as a browser and doesn't keep what it's connected to.",
            names: [13 ..< 28],
            spoken: "Sight treats Example Browser as a browser and doesn't keep what it's connected to."
        )

        /// An agent that Sight treats as a browser, with a project, its connections and why there are no places.
        static let browserAgent = AgentRow(
            id: AgentRow.Identity(6),
            kind: .agent,
            name: name("Example Browser"),
            state: plain("Working for 12 min"),
            project: project("search-indexer"),
            totals: plain("8 connections · sent 2.0 MB"),
            unkept: browserWhy,
            sent: plain("sent 2.0 MB")
        )

        /// The same as a bot, which has no project and can be reached from another device: every line a middle cell has
        /// after its first.
        static let browserBot = AgentRow(
            id: AgentRow.Identity(7),
            kind: .bot,
            name: name("Example Browser"),
            state: plain("Always on · 19 days"),
            totals: plain("8 connections · sent 2.0 MB"),
            unkept: browserWhy,
            exposure: plain("Reachable from your network")
        )

        /// A list with one agent of the sample day, and an agent and a bot that Sight treats as browsers. No frame
        /// draws it.
        static let listWithBrowsers = AgentsList(
            status: "2 agents are working, and 1 bot is always on.",
            agents: [claudeCode, browserAgent],
            bots: [browserBot]
        )
    }
#endif
