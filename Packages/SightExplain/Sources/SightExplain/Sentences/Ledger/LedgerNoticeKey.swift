// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand in place of the destinations list when it cannot be shown (F4, Unavailable; `WordsKey` says how
/// they are looked up). F4's second sentence, "Turn on network visibility to see who your Mac is talking to.", has no
/// key until there is something to turn on.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerNoticeKey: WordsKey {
    /// "Connections aren't visible yet." (copy guide §5, F4, Unavailable).
    case connectionsNotVisible
    /// "Sight couldn't read today's connections." Proposal: a read did not answer in time, or gave what cannot be
    /// right.
    case connectionsNotRead

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .connectionsNotVisible:
            LocalizedStringResource(
                "Connections aren't visible yet.",
                comment: "In place of the destinations list, while Sight cannot see connections."
            )
        case .connectionsNotRead:
            LocalizedStringResource(
                "Sight couldn't read today's connections.",
                comment: "In place of the destinations list, when reading them took too long and was given up."
            )
        }
    }
}
