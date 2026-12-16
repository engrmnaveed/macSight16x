// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which page of the Agents section is shown: the list of agents and bots (B6), or one session's page (B7, and B8 at
/// 4×), which has a back button to the list.
///
/// A session is named by its identifier alone. A project, a program or a host name is observed data, so it never
/// belongs to a value that is compared, hashed or logged (hard rule 4). Nothing of the route is kept between runs: a
/// session lasts as long as the app runs, and Agents always opens on its list (`MainWindowState`).
public enum AgentsRoute: Sendable, Hashable {
    /// The list of agents and bots (B6).
    case list
    /// One session's page (B7, B8).
    case session(SessionID)

    /// The session the page is of, or `nil` on the list.
    public var session: SessionID? {
        switch self {
        case .list: nil
        case let .session(session): session
        }
    }

    /// Whether the route is a session's page, which has a back button.
    public var isSession: Bool {
        session != nil
    }
}
