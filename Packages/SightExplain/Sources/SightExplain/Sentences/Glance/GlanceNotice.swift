// SPDX-License-Identifier: Apache-2.0

/// What Glance says under its strip in place of the agents, where there is nothing to list or nothing can be (F1).
public enum GlanceNotice: Sendable, Hashable, CaseIterable {
    /// Nothing has been online: "Nothing yet. Activity appears here as soon as something on your Mac goes online." It
    /// is true only where the source tells of every connection, so it is never said on a day of looks
    /// (`ListedDay.isOfLooks`).
    case nothingYet
    /// This build reads no connections, or has not looked yet: "Connections aren't visible yet."
    case notVisibleYet
    /// There is a source of connections and it cannot look: "Connections aren't being watched right now."
    case notWatched
    /// A read did not answer in time: "Sight couldn't read today's connections." They are read again within a minute.
    case notRead

    /// The sentence.
    public var text: Sentence {
        let words = switch self {
        case .nothingYet: GlanceNoticeKey.nothingYet.text()
        case .notVisibleYet: LedgerNoticeKey.connectionsNotVisible.text()
        case .notWatched: GlanceNoticeKey.notWatched.text()
        case .notRead: LedgerNoticeKey.connectionsNotRead.text()
        }
        return Sentence(body: words)
    }
}
