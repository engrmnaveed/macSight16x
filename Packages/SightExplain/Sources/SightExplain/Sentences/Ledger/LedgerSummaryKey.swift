// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that speak of the day as a whole beside the destinations list (B9, F4): how many places this Mac talked
/// to, what may have been missed, and that more will appear (`WordsKey` says how they are looked up; `LedgerSummary`
/// which are said).
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §15.2.
enum LedgerSummaryKey: WordsKey {
    // The first sentence. How many places is `AgentRowKey`'s "41 services" or, where none has a name, "2 addresses",
    // with `ConnectionPhrase.atLeast`'s "at least 26" in the number's place. A day of looks has the count below.

    /// "214 different addresses": on a day of looks, whose list is by program. An address that two programs were
    /// connected to stands in both rows, so the rows add up to more. One is "1 address". Proposal.
    case differentAddresses

    /// "Today this Mac talked to 41 services."
    /// Part of B9's "Today this Mac talked to 41 services. 2 addresses Sight doesn't recognize were stopped."
    case talkedToday
    /// "This Mac has talked to 1 service so far." (F4, Very little).
    case talkedSoFar
    /// "Sight saw this Mac talk to 26 services today.": where something may have been missed, or places that are not
    /// kept or are another account's are not counted. Proposal (the lead's ruling Q7 on M2-13).
    case sawToday
    /// "Sight saw this Mac connected to 214 different addresses today.": where no source counts what a connection
    /// carries, so that all that is known is that one was open, and not who opened it. Proposal (the lead's ruling A2
    /// on M2-13).
    case sawConnected
    /// "Nothing yet." (F4, Empty).
    case nothingYet
    /// "Sight has seen nothing go online today.": where something may have been missed. Proposal.
    case nothingSeen

    // The same on a day that began when the person erased the activity, not at midnight: "today" would speak of
    // connections that are gone.

    /// "This Mac has talked to 26 services since 14:00." Proposal.
    case talkedSince
    /// "Sight has seen this Mac talk to 26 services since 14:00." Proposal.
    case sawSince
    /// "Sight has seen this Mac connected to 214 different addresses since 14:00." Proposal.
    case sawConnectedSince
    /// "Nothing since 14:00." Proposal.
    case nothingSince
    /// "Sight has seen nothing go online since 14:00." Proposal.
    case nothingSeenSince
    /// "You erased the activity at 14:00, so nothing from before then is here.": the first line under each of them.
    /// Proposal.
    case erased

    // The second.

    /// "2 addresses Sight doesn't recognize were stopped."
    /// Part of B9's "Today this Mac talked to 41 services. 2 addresses Sight doesn't recognize were stopped."
    case addressesStopped
    /// "1 address Sight doesn't recognize was stopped." Proposal.
    case addressStopped

    // What the first leaves out, or may have missed.

    /// "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted.": one still open
    /// when it ran again is. Proposal.
    case gapNotRunning
    /// "Sight wasn't looking from 03:25 to 07:41, so any connections made then may not be counted.": it ran and had not
    /// begun to look, or why is not known, and the line claims no reason. Proposal.
    case gapNotLooking
    /// "Sight may have missed connections from 03:25 to 07:41." Proposal, in the owner's words of 30 December 2026.
    case gap
    /// "Sight may have missed connections around 03:25." Proposal.
    case gapAround
    /// "Sight may have missed connections 5 times on this day.": a day that is looked back at is not today. Proposal,
    /// in the owner's words of 30 December 2026.
    case manyGaps
    /// "Sight may have missed connections 5 times in this session." The count covers one session (copy guide §5).
    case sessionGaps
    /// "Sight may have missed connections in this session." Some gaps have no times to compare (copy guide §5).
    case sessionGapsUncounted
    /// "Sight has read connections only through 08:00, so any made since then may not be counted.": they were read less
    /// far than now. It promises no later count, since a source that has stopped never gives one. The Agents list and a
    /// session's page say it too (`Sentence.connectionsBehind(_:context:)`). Proposal.
    case readOnlyThrough
    /// "Sight hasn't read the latest connections, so some may not be counted.": the same, where they were never read,
    /// or only through a time before the day began. Proposal.
    case latestNotRead
    /// "Sight looked every 5 seconds from 03:00 to 03:25, so short connections may have been missed." Proposal.
    case looked
    /// "Sight looked at intervals from 03:00 to 03:25, so short connections may have been missed." Proposal.
    case lookedAtIntervals
    /// "Sight looks every 5 seconds, so short connections can be missed." Proposal.
    case shortMissed
    /// "Sight looks at intervals, so short connections can be missed." Proposal.
    case shortMissedAtIntervals
    /// "More connections were open at once than Sight can follow, so some may not be counted yet.": each is once it
    /// ends. Proposal.
    case notFollowed
    /// "Some of what Sight stored today couldn't be read, so there may have been more connections than it shows.": as
    /// when a later version wrote it. It says no number, since how many there are is not known exactly
    /// (`DayTelling.unreadable`). The activity timeline says it too. Proposal.
    case someUnreadable
    /// "Sight can't see lookups on this Mac, so it has no names for these addresses.": on a day no source of names saw.
    /// Of one address it is the guide's own line, `InspectorKey.namesNotCoveredWhy`. Proposal (the lead's ruling R4).
    case noNames
    /// "Sight can't see how much each app sends or receives.": on a day no source of amounts saw. The words the
    /// System section and Glance's network dropdown say already (copy guide §5).
    case noAmounts
    /// "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't counted."
    /// Proposal (`../decisions.md` #98). The places of a browser that is not on the list are counted.
    case browsersNotCounted
    /// "Some connections may be web pages. Sight doesn't keep what they were connected to, so those places aren't
    /// counted." The web helper alone (copy guide §5).
    case webPagesNotCounted
    /// "Some connections may be web pages. Sight doesn't keep what they or the apps on your list of browsers are
    /// connected to, so those places aren't counted." The web helper and listed browsers (copy guide §5).
    case webPagesAndBrowsersNotCounted
    /// "Sight couldn't keep the addresses of some connections, so those places aren't counted.": those of programs that
    /// could not be told from a browser in time, none of which is known to be one. Proposal (`../decisions.md` #98).
    case placesNotCounted
    /// "Sight doesn't keep what the apps on your list of browsers are connected to and couldn't keep the addresses of
    /// some other connections, so those places aren't counted.": both on one day. Proposal (`../decisions.md` #98).
    case browsersAndPlacesNotCounted
    /// "Another account's places aren't counted." Proposal (`../decisions.md` #62 a).
    case anotherAccountsNotCounted

    // Under a list with nothing or one place in it.

    /// "Destinations appear here as soon as something on your Mac goes online." (F4, Empty).
    case destinationsAppear
    /// "More appear as apps and agents go online." (F4, Very little).
    case moreAppear
}

extension LedgerSummaryKey {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .differentAddresses:
            LocalizedStringResource(
                "\(first) different addresses",
                comment: "In the day's summary. The argument is a count (2 or more), or 'at least' and a count."
            )
        case .talkedToday:
            LocalizedStringResource(
                "Today this Mac talked to \(first).",
                comment: "The day's summary. The argument is a count with its word, such as '41 services'."
            )
        case .talkedSoFar:
            LocalizedStringResource(
                "This Mac has talked to \(first) so far.",
                comment: "The day's summary with one place. The argument is '1 service' or '1 address'."
            )
        case .sawToday:
            LocalizedStringResource(
                "Sight saw this Mac talk to \(first) today.",
                comment: "The day's summary when some may have been missed. The argument is such as '26 services'."
            )
        case .sawConnected:
            LocalizedStringResource(
                "Sight saw this Mac connected to \(first) today.",
                comment: "The day's summary with no amounts known. The argument is such as '214 different addresses'."
            )
        case .nothingYet:
            LocalizedStringResource(
                "Nothing yet.",
                comment: "The destinations list is empty: nothing went online today."
            )
        case .nothingSeen:
            LocalizedStringResource(
                "Sight has seen nothing go online today.",
                comment: "The destinations list is empty, and Sight may have missed something."
            )
        case .talkedSince:
            LocalizedStringResource(
                "This Mac has talked to \(first) since \(second).",
                comment: "The day's summary after the activity was erased. Such as '26 services', and a time."
            )
        case .sawSince:
            LocalizedStringResource(
                "Sight has seen this Mac talk to \(first) since \(second).",
                comment: "The same when some may have been missed. Such as '26 services', and a time."
            )
        case .sawConnectedSince:
            LocalizedStringResource(
                "Sight has seen this Mac connected to \(first) since \(second).",
                comment: "The same when no amounts are known. Such as '214 different addresses', and a time."
            )
        case .nothingSince:
            LocalizedStringResource(
                "Nothing since \(first).",
                comment: "Nothing went online since the activity was erased. The argument is a time."
            )
        case .nothingSeenSince:
            LocalizedStringResource(
                "Sight has seen nothing go online since \(first).",
                comment: "The same when Sight may have missed something. The argument is a time."
            )
        case .erased:
            LocalizedStringResource(
                "You erased the activity at \(first), so nothing from before then is here.",
                comment: "Under the day's summary on the day the activity was erased. The argument is a time."
            )
        case .addressesStopped:
            LocalizedStringResource(
                "\(first) addresses Sight doesn't recognize were stopped.",
                comment: "After the day's summary. The argument is a count (2 or more), or 'At least' and a count."
            )
        case .addressStopped:
            LocalizedStringResource(
                "\(first) address Sight doesn't recognize was stopped.",
                comment: "After the day's summary. The argument is 1, or 'At least 1'."
            )
        case .gapNotRunning:
            LocalizedStringResource(
                "Sight wasn't running from \(first) to \(second), so any connections made then may not be counted.",
                comment: "Under the day's summary. The arguments are two times, such as 03:25 and 07:41."
            )
        case .gapNotLooking:
            LocalizedStringResource(
                "Sight wasn't looking from \(first) to \(second), so any connections made then may not be counted.",
                comment: "Under the day's summary, for a reason not known. Two times, such as 03:25 and 07:41."
            )
        case .gap:
            LocalizedStringResource(
                "Sight may have missed connections from \(first) to \(second).",
                comment: "Under the day's summary. The arguments are two times, such as 03:25 and 07:41."
            )
        case .gapAround:
            LocalizedStringResource(
                "Sight may have missed connections around \(first).",
                comment: "Under the day's summary: for less than a minute. The argument is a time, such as 03:25."
            )
        case .manyGaps:
            LocalizedStringResource(
                "Sight may have missed connections \(first) times on this day.",
                comment: "Under a page's figures, or over the activity timeline. The argument is how many (2 or more)."
            )
        case .sessionGaps:
            LocalizedStringResource(
                "Sight may have missed connections \(first) times in this session.",
                comment: "Under a session's figures. The argument is how many times (2 or more)."
            )
        case .sessionGapsUncounted:
            LocalizedStringResource(
                "Sight may have missed connections in this session.",
                comment: "Under a session's figures when there are too many gaps to tell which overlapped it."
            )
        case .readOnlyThrough:
            LocalizedStringResource(
                "Sight has read connections only through \(first), so any made since then may not be counted.",
                comment: "Under a page's figures, while Sight is behind. The argument is a time, such as 08:00."
            )
        case .latestNotRead:
            LocalizedStringResource(
                "Sight hasn't read the latest connections, so some may not be counted.",
                comment: "Under a page's figures, before Sight has read any of the day's connections."
            )
        case .looked:
            LocalizedStringResource(
                "Sight looked every \(first) from \(second) to \(third), so short connections may have been missed.",
                comment: "Under the day's summary. The arguments are such as '5 seconds', and two times."
            )
        case .lookedAtIntervals:
            LocalizedStringResource(
                "Sight looked at intervals from \(first) to \(second), so short connections may have been missed.",
                comment: "Under the day's summary, where the interval is not known. The arguments are two times."
            )
        case .shortMissed:
            LocalizedStringResource(
                "Sight looks every \(first), so short connections can be missed.",
                comment: "Under the day's summary, without network visibility. The argument is such as '5 seconds'."
            )
        case .shortMissedAtIntervals:
            LocalizedStringResource(
                "Sight looks at intervals, so short connections can be missed.",
                comment: "Under the day's summary, without network visibility, before the interval is known."
            )
        case .notFollowed:
            LocalizedStringResource(
                "More connections were open at once than Sight can follow, so some may not be counted yet.",
                comment: "Under the day's summary."
            )
        case .someUnreadable:
            LocalizedStringResource(
                """
                Some of what Sight stored today couldn't be read, \
                so there may have been more connections than it shows.
                """,
                comment: "Under the day's summary, or over the activity timeline."
            )
        case .noNames:
            LocalizedStringResource(
                "Sight can't see lookups on this Mac, so it has no names for these addresses.",
                comment: "Under the day's summary, when every destination is an address with no name."
            )
        case .noAmounts:
            LocalizedStringResource(
                "Sight can't see how much each app sends or receives.",
                comment: "Under the day's summary, when no amount can be counted. The System section says it too."
            )
        case .browsersNotCounted:
            LocalizedStringResource(
                """
                Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't \
                counted.
                """,
                comment: "Under the day's summary, on a day an app on the list of browsers went online."
            )
        case .webPagesNotCounted:
            LocalizedStringResource(
                """
                Some connections may be web pages. Sight doesn't keep what they were connected to, so those places \
                aren't counted.
                """,
                comment: "Under the day's summary, when only the system web helper had its places left out."
            )
        case .webPagesAndBrowsersNotCounted:
            LocalizedStringResource(
                """
                Some connections may be web pages. Sight doesn't keep what they or the apps on your list of browsers \
                are connected to, so those places aren't counted.
                """,
                comment: "Under the day's summary, when only the web helper and browsers had places left out."
            )
        case .placesNotCounted:
            LocalizedStringResource(
                "Sight couldn't keep the addresses of some connections, so those places aren't counted.",
                comment: "Under the day's summary: connections of programs that aren't known to be browsers."
            )
        case .browsersAndPlacesNotCounted:
            LocalizedStringResource(
                """
                Sight doesn't keep what the apps on your list of browsers are connected to and couldn't keep the \
                addresses of some other connections, so those places aren't counted.
                """,
                comment: "Under the day's summary, on a day with both a listed browser's connections and such others."
            )
        case .anotherAccountsNotCounted:
            LocalizedStringResource(
                "Another account's places aren't counted.",
                comment: "Under the day's summary, on a day another account of this Mac went online."
            )
        case .destinationsAppear:
            LocalizedStringResource(
                "Destinations appear here as soon as something on your Mac goes online.",
                comment: "Under 'Nothing yet.' in the destinations list."
            )
        case .moreAppear:
            LocalizedStringResource(
                "More appear as apps and agents go online.",
                comment: "Under a destinations list with one place."
            )
        }
    }
}
