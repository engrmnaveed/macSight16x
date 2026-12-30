// SPDX-License-Identifier: Apache-2.0

// Previews are for debug builds: previews and tests. A release build has none.
#if DEBUG

    extension AgentsSamples {
        /// Where an agent works and the app it runs inside ("acme-api · Inside Terminal"), as the list's feed gives
        /// it. `SessionSamplesTests` holds these to the words the app makes.
        static func place(_ project: String, inside app: String) -> AgentWords {
            let lead = project + " · Inside "
            let start = lead.unicodeScalars.count
            return AgentWords(
                text: lead + app,
                names: [0 ..< project.unicodeScalars.count, start ..< start + app.unicodeScalars.count],
                spoken: "“\(project)” · Inside \(app)"
            )
        }

        static let inTerminal = AgentRow(
            id: AgentRow.Identity(1),
            kind: .agent,
            name: name("Claude Code"),
            state: plain("Working for 50 min"),
            project: place("acme-api", inside: "Terminal"),
            totals: plain("14 services, 2 new · sent 3.4 MB"),
            sent: plain("sent 3.4 MB")
        )

        static let inXcode = AgentRow(
            id: AgentRow.Identity(2),
            kind: .agent,
            name: name("Claude Code"),
            state: plain("Working for 1 h 15 min"),
            project: place("storefront-web", inside: "Xcode"),
            totals: plain("6 services · sent 1.1 MB"),
            sent: plain("sent 1.1 MB")
        )

        /// Two sessions of one agent in two apps, and one of which nothing says what it runs inside. No frame draws it,
        /// and it is not the sample day's list, which says it of one session: "Inside Cursor".
        static let listInsideApps = AgentsList(
            status: "2 agents are working, and 1 is idle.",
            agents: [inTerminal, inXcode, codex]
        )
    }

    extension SessionSamples {
        /// B7's session with the app it runs inside.
        static let inTerminal = AgentSessionPage(
            id: AgentRow.Identity(1),
            header: AgentSessionHeader(
                kind: .agent,
                name: AgentWords(name: "Claude Code"),
                project: AgentsSamples.place("acme-api", inside: "Terminal"),
                state: AgentWords(plain: "Working for 50 min")
            ),
            notReadAgain: nil,
            summary: sentence,
            notice: nil,
            timeline: timeline(),
            ledger: ledger
        )
    }
#endif
