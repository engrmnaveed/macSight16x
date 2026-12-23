// SPDX-License-Identifier: Apache-2.0

/// Why the destinations list cannot be shown (F4, Unavailable), in words that stand in its place.
public enum LedgerNotice: Sendable, Hashable, CaseIterable {
    /// Sight has no source of connections yet.
    case notVisibleYet
    /// The day's connections could not be read now. They are read again within a minute.
    case notRead

    /// The heading: "Connections aren't visible yet."
    public var title: Sentence {
        let key: LedgerNoticeKey = switch self {
        case .notVisibleYet: .connectionsNotVisible
        case .notRead: .connectionsNotRead
        }
        return Sentence(body: key.text())
    }

    /// The line under the heading, or `nil`: "It tries again every minute."
    public var detail: Sentence? {
        switch self {
        case .notVisibleYet: nil
        case .notRead: Sentence(body: AgentsNoticeKey.triesAgain.text())
        }
    }
}
