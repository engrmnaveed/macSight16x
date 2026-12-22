// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the connections list and the connection inspector, in US English, the base localization. What
/// they say of a connection is an input, made by `SightExplain`; these are the view's own. Each one the frame or the
/// guide does not fix is a proposal, listed in views.md §15.8.
enum ConnectionsText {
    // MARK: The list (B10)

    /// The list's heading, and its name for VoiceOver (B10).
    static let connections = String(
        localized: "Connections",
        bundle: .module,
        comment: "Heading of the list of connections beside the connection inspector (B10)."
    )

    /// The Time column's title (B10).
    static let columnTime = String(
        localized: "Time",
        bundle: .module,
        comment: "Title of the column of the connections list that shows when each was first seen (B10)."
    )

    /// The Remote host column's title (B10).
    static let columnRemoteHost = String(
        localized: "Remote host",
        bundle: .module,
        comment: "Title of the column of the connections list that shows the far end (B10)."
    )

    /// Under the list while the pane is open (B10).
    static let newestFirstWithPane = String(
        localized: "Newest first. The selected connection is shown on the right.",
        bundle: .module,
        comment: "Under the connections list, while the inspector is open beside it (B10)."
    )

    /// Under the list while no connection is selected: the frame's first sentence. Proposed.
    static let newestFirst = String(
        localized: "Newest first.",
        bundle: .module,
        comment: "Under the connections list, while no connection is selected."
    )

    /// Under a list that leaves out older connections. The number arrives formatted. Proposed.
    static func onlyNewest(_ count: String) -> String {
        String(
            localized: "Only the newest \(count) are listed.",
            bundle: .module,
            comment: "Under the connections list when there were more connections than it lists."
        )
    }

    // MARK: The pane (B10)

    /// The pane's name for VoiceOver (B10: `aria-label`).
    static let inspector = String(
        localized: "Connection inspector",
        bundle: .module,
        comment: "VoiceOver name of the pane that shows the facts of one connection (B10)."
    )

    /// The path diagram's name for VoiceOver. Proposed.
    static let path = String(
        localized: "Path",
        bundle: .module,
        comment: "VoiceOver name of the diagram of a connection: the app, the process, the host and the address."
    )

    /// The chip beside an agent's name (B10).
    static let agent = String(
        localized: "Agent",
        bundle: .module,
        comment: "Chip beside a name in the connection inspector: the actor is an agent (B10)."
    )

    /// The chip beside a bot's name, after the frame's "Agent". Proposed.
    static let bot = String(
        localized: "Bot",
        bundle: .module,
        comment: "Chip beside a name in the connection inspector: the actor is a bot."
    )
}
