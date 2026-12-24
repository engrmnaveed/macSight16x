// SPDX-License-Identifier: Apache-2.0

import SightUI

/// Which of the main window's pages have connections looked at often while they can be seen, and what the window
/// claims for them on the attention board (docs/engineering/views.md §11.1).
public extension SystemPresence {
    /// What the window's page claims for connections now: a claim while the page shows them and can be seen, nothing
    /// otherwise. The app claims it for `.connections`, at each change of the presence.
    var connectionsClaim: AttentionBoard.Claim {
        section.showsConnections && canBeSeen(section) ? AttentionBoard.Claim(connections: true) : .none
    }
}

extension MainSection {
    /// Whether the section's pages show connections as they come: Activity, Agents with a session's page, and
    /// Network. Now is a glance at the day, read once a minute, so the slower look is enough for it.
    var showsConnections: Bool {
        switch self {
        case .activity, .agents, .network: true
        case .now, .access, .scopes, .system: false
        }
    }
}
