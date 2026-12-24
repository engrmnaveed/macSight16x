// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of `GlanceNotice` that no other page has (`WordsKey` says how they are looked up). The rest are
/// `LedgerNoticeKey`'s, one key wherever they are shown.
enum GlanceNoticeKey: WordsKey {
    /// "Nothing yet. Activity appears here as soon as something on your Mac goes online." (F1, Empty).
    case nothingYet
    /// "Connections aren't being watched right now." (copy guide §4, protection failed, where agents are listed; C6).
    case notWatched

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .nothingYet:
            LocalizedStringResource(
                "Nothing yet. Activity appears here as soon as something on your Mac goes online.",
                comment: "In Glance, in place of the agents, before anything has been online."
            )
        case .notWatched:
            LocalizedStringResource(
                "Connections aren't being watched right now.",
                comment: "In Glance, in place of the agents, while Sight cannot look at connections."
            )
        }
    }
}
