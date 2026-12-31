// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// Now shows this in place of all the lines since the last look (copy guide §5).
    static var tooMuchActivity: Sentence {
        Sentence(body: RecordingKey.tooMuchActivity.text())
    }
}

/// Why the day's connections cannot be shown, on the pages that list them, in words that stand in the list's place
/// (F4 and F2, Unavailable).
public enum LedgerNotice: Sendable, Hashable {
    /// Sight has no source of connections yet.
    case notVisibleYet
    /// The day's connections could not be read now. They are read again within a minute.
    case notRead
    /// What Sight stored is being cleared of where browsers connected, and none of it is read until that is done.
    case clearing
    /// It could not be cleared, since the disk has too little room: with how much has to be free, as a person reads
    /// it, or `nil` where that is not known. It is tried again within the hour.
    case noRoom(needed: String?)
    /// It could not be cleared for another reason. It is tried again within the hour.
    case clearingFailed
    /// What Sight stores did not open when it started, so nothing is read or kept until it starts again.
    case notOpened

    /// Why a day came without its past connections.
    public init(_ closed: PastClosed, formatter: SightFormatter) {
        self = switch closed {
        case .clearing: .clearing
        case let .noRoom(needed): .noRoom(needed: needed.map(formatter.byteSize))
        case .clearingFailed: .clearingFailed
        case .notReadable: .notRead
        case .notOpened: .notOpened
        }
    }

    /// The heading: "Connections aren't visible yet."
    public var title: Sentence {
        let key: LedgerNoticeKey = switch self {
        case .notVisibleYet: .connectionsNotVisible
        case .notRead: .connectionsNotRead
        case .clearing, .noRoom, .clearingFailed: .connectionsNotShown
        case .notOpened: .storeNotOpened
        }
        return Sentence(body: key.text())
    }

    /// The line under the heading, or `nil`: "It tries again every minute."
    public var detail: Sentence? {
        switch self {
        case .notVisibleYet: nil
        case .notRead: Sentence(body: AgentsNoticeKey.triesAgain.text())
        case .clearing: Sentence(body: LedgerNoticeKey.clearingFirst.text())
        case let .noRoom(needed?): Sentence(body: LedgerNoticeKey.notClearedNeedsRoom.text(needed))
        case .noRoom(nil): Sentence(body: LedgerNoticeKey.notClearedDiskFull.text())
        case .clearingFailed: Sentence(body: LedgerNoticeKey.notCleared.text())
        case .notOpened: Sentence(body: LedgerNoticeKey.nothingRecorded.text())
        }
    }
}
