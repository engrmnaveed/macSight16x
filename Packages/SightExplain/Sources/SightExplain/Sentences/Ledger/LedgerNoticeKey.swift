// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand in place of the day's connections when they cannot be shown (F4 and F2, Unavailable; `WordsKey`
/// says how they are looked up). F4's second sentence, "Turn on network visibility to see who your Mac is talking to.",
/// has no key until there is something to turn on.
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerNoticeKey: WordsKey {
    /// "Connections aren't visible yet." (copy guide §5, F4, Unavailable).
    case connectionsNotVisible
    /// "Sight couldn't read today's connections." Proposal: a read did not answer in time, or gave what cannot be
    /// right, or the store could not be read.
    case connectionsNotRead
    /// "Today's connections can't be shown yet." Proposal: what is stored is still to be cleared of where browsers
    /// connected. The line under it says why.
    case connectionsNotShown
    /// "Sight is clearing stored data first." Proposal.
    case clearingFirst
    /// "Sight couldn't clear stored data: it needs about 1.2 GB of free space. It tries again within the hour."
    /// Proposal.
    case notClearedNeedsRoom
    /// "Sight couldn't clear stored data: the disk has too little free space. It tries again within the hour."
    /// Proposal: the same, where how much it needs is not known.
    case notClearedDiskFull
    /// "Sight couldn't clear stored data. It tries again within the hour." Proposal.
    case notCleared
    /// "Sight couldn't open its stored data." Proposal: the store did not open at this start.
    case storeNotOpened
    /// "It tries again the next time it starts. Until then, no connections are recorded." Proposal.
    case nothingRecorded
    /// "Sight saw too much activity to sum up here." Proposal for Now.
    case tooMuchActivity

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .tooMuchActivity:
            LocalizedStringResource(
                "Sight saw too much activity to sum up here.",
                comment: "Under Since you last looked, in place of the lines."
            )
        case .connectionsNotVisible:
            LocalizedStringResource(
                "Connections aren't visible yet.",
                comment: "In place of the day's connections, while Sight cannot see any."
            )
        case .connectionsNotRead:
            LocalizedStringResource(
                "Sight couldn't read today's connections.",
                comment: "In place of the day's connections, when reading them took too long and was given up."
            )
        case .connectionsNotShown:
            LocalizedStringResource(
                "Today's connections can't be shown yet.",
                comment: "In place of the day's connections. A line under it says what has to be done first."
            )
        case .clearingFirst:
            LocalizedStringResource(
                "Sight is clearing stored data first.",
                comment: "Under 'Today's connections can't be shown yet.'"
            )
        case .notClearedNeedsRoom:
            LocalizedStringResource(
                """
                Sight couldn't clear stored data: it needs about \(first) of free space. \
                It tries again within the hour.
                """,
                comment: "Under 'Today's connections can't be shown yet.' The argument is a size, such as '1.2 GB'."
            )
        case .notClearedDiskFull:
            LocalizedStringResource(
                "Sight couldn't clear stored data: the disk has too little free space. It tries again within the hour.",
                comment: "Under 'Today's connections can't be shown yet.', where the size it needs is not known."
            )
        case .notCleared:
            LocalizedStringResource(
                "Sight couldn't clear stored data. It tries again within the hour.",
                comment: "Under 'Today's connections can't be shown yet.'"
            )
        case .storeNotOpened:
            LocalizedStringResource(
                "Sight couldn't open its stored data.",
                comment: "In place of the day's connections, until Sight starts again."
            )
        case .nothingRecorded:
            LocalizedStringResource(
                "It tries again the next time it starts. Until then, no connections are recorded.",
                comment: "Under 'Sight couldn't open its stored data.' 'It' is Sight."
            )
        }
    }
}
