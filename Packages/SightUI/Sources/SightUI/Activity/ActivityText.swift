// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The fixed words of the activity timeline, in US English, the base localization. Sentences that say what happened
/// are inputs, made by `SightExplain`; these are the view's own. Each one the guide does not fix is a proposal, listed
/// in views.md §13.5 and §13.8.
enum ActivityText {
    /// The timeline's name for VoiceOver: B3's name for its card (`aria-label`). Proposed.
    static let feed = String(
        localized: "Activity feed",
        bundle: .module,
        comment: "VoiceOver name of the activity timeline, the list of what happened (B3)."
    )

    /// What Activity says while this build has no source of connections (live mode before M2-07; the lead's ruling D8
    /// on M2-11): the first sentence of the copy guide's "Network visibility off", without the second sentence and
    /// without "Turn on", since there is nothing to turn on yet. Proposed.
    static let connectionsNotVisible = String(
        localized: "Connections aren't visible yet.",
        bundle: .module,
        comment: "Activity's Unavailable state while Sight has no source of connections (F2). No button follows it."
    )

    // MARK: The chips (B3, F2)

    /// The chips' name for VoiceOver: the frames' `aria-label`. Proposed.
    static let chips = String(
        localized: "Show",
        bundle: .module,
        comment: "VoiceOver name of the chips above the activity timeline that choose which lines it shows (B3)."
    )

    /// The chip that shows every line (B3).
    static let chipAll = String(
        localized: "All",
        bundle: .module,
        comment: "Chip above the activity timeline: every line (B3)."
    )

    /// The chip that shows the lines that start "New:" (B3).
    static let chipNew = String(
        localized: "New",
        bundle: .module,
        comment: "Chip above the activity timeline: lines about a first contact, which start with \"New:\" (B3)."
    )

    /// The chip that shows the lines that start "Held:" or "Stopped:" (B3).
    static let chipHeldAndStopped = String(
        localized: "Held and stopped",
        bundle: .module,
        comment: "Chip above the activity timeline: lines that start with \"Held:\" or \"Stopped:\" (B3)."
    )

    /// A chip's help tag, read by VoiceOver too, while it keeps no line and is disabled. Proposed.
    static let chipNothing = String(
        localized: "Nothing to show yet",
        bundle: .module,
        comment: "Help tag of a disabled chip above the activity timeline: no line belongs to it."
    )

    // MARK: Groups (B3, F2; ruling D9)

    /// The newest group's header (B3).
    static let justNow = String(
        localized: "Just now",
        bundle: .module,
        comment: "Header of the activity timeline's group for the last 10 minutes (B3)."
    )

    /// Today's other group's header (B3).
    static let earlierToday = String(
        localized: "Earlier today",
        bundle: .module,
        comment: "Header of the activity timeline's group for today before the last 10 minutes (B3)."
    )

    /// An hour's header on a day of many lines: "10:00 AM to now", "9:00 AM to 10:00 AM" (F2, Very much), and on
    /// another day "Yesterday, 9:00 PM to 10:00 PM" (proposed).
    static func hour(from start: String, to end: String?, day: String?) -> String {
        switch (end, day) {
        case (nil, _):
            String(
                localized: "\(start) to now",
                bundle: .module,
                comment: "Activity header for the hour that holds now (F2). The argument is a clock time."
            )
        case let (end?, nil):
            String(
                localized: "\(start) to \(end)",
                bundle: .module,
                comment: "Activity header for an earlier hour of today (F2). The arguments are clock times."
            )
        case let (end?, day?):
            String(
                localized: "\(day), \(start) to \(end)",
                bundle: .module,
                comment: "Activity header for an hour of another day. The arguments are a day and two clock times."
            )
        }
    }

    /// How many lines a header holds: "1 event", "12 events" (F2, Very much: "1,912 events").
    static func events(_ count: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "\(count) event",
                bundle: .module,
                comment: "Count under an activity timeline header, for one. The argument is the formatted number 1."
            )
            : String(
                localized: "\(count) events",
                bundle: .module,
                comment: "Count under an activity timeline header. The argument is a formatted number."
            )
    }

    // MARK: The addresses under a line

    /// When an address was seen, from its first time to its last: "between 9:25 AM and 9:57 AM". Proposed.
    static func between(_ first: String, and last: String) -> String {
        String(
            localized: "between \(first) and \(last)",
            bundle: .module,
            comment: "Beside an address under an activity line: when it was seen. The arguments are clock times."
        )
    }

    /// When an address was first seen, while a connection to it is open: "since 9:30 AM". Proposed.
    static func since(_ first: String) -> String {
        String(
            localized: "since \(first)",
            bundle: .module,
            comment: "Beside an address under an activity line, connected now: when it was first seen. A clock time."
        )
    }

    // MARK: States (F2)

    /// Empty, the first sentence (copy guide, state sheets).
    static let emptyTitle = String(
        localized: "Nothing yet.",
        bundle: .module,
        comment: "Activity's Empty state, first line, in a heading (F2)."
    )

    /// Empty, the second sentence (copy guide, state sheets).
    static let emptyDetail = String(
        localized: "Activity appears here as soon as something on your Mac goes online.",
        bundle: .module,
        comment: "Activity's Empty state, under \"Nothing yet.\" (F2)."
    )

    /// Very little: the closing sentence under a short list (copy guide, state sheets).
    static let complete = String(
        localized: "That's everything so far today.",
        bundle: .module,
        comment: "Under a short activity timeline: the list is complete (F2, Very little)."
    )

    // MARK: The 4× table (B4)

    /// The table's name for VoiceOver: B4's name for its card (`aria-label`). Proposed.
    static let table = String(
        localized: "Activity table",
        bundle: .module,
        comment: "VoiceOver name of the activity table at 4×, the rows of what happened (B4)."
    )

    /// The Time column's title (B4).
    static let columnTime = String(
        localized: "Time",
        bundle: .module,
        comment: "Column title in the activity table: when it happened (B4)."
    )

    /// The Actor column's title (B4).
    static let columnActor = String(
        localized: "Actor",
        bundle: .module,
        comment: "Column title in the activity table: who did it, an app, agent, bot or macOS (B4)."
    )

    /// The What happened column's title (B4).
    static let columnWhat = String(
        localized: "What happened",
        bundle: .module,
        comment: "Column title in the activity table: what the actor did (B4)."
    )

    /// The Destination column's title (B4).
    static let columnDestination = String(
        localized: "Destination",
        bundle: .module,
        comment: "Column title in the activity table: the service or host it talked to (B4)."
    )

    /// The Sent column's title (B4; copy guide §2: "Sent / Received" at 4×).
    static let columnSent = String(
        localized: "Sent",
        bundle: .module,
        comment: "Column title in the activity table: how much was sent (B4)."
    )

    /// The Received column's title (B4).
    static let columnReceived = String(
        localized: "Received",
        bundle: .module,
        comment: "Column title in the activity table: how much was received (B4)."
    )

    /// The Verdict column's title (B4).
    static let columnVerdict = String(
        localized: "Verdict",
        bundle: .module,
        comment: "Column title in the activity table: what Sight's policy did with it (B4)."
    )

    /// What VoiceOver says of the column the table is sorted by, from the least to the most. Proposed.
    static let sortedAscending = String(
        localized: "Sorted ascending",
        bundle: .module,
        comment: "VoiceOver value of the activity table's column title it is sorted by, oldest or smallest first."
    )

    /// What VoiceOver says of the column the table is sorted by, from the most to the least. Proposed.
    static let sortedDescending = String(
        localized: "Sorted descending",
        bundle: .module,
        comment: "VoiceOver value of the activity table's column title it is sorted by, newest or largest first."
    )

    /// An amount as VoiceOver reads it in a row, after its column's title: "Sent 2.1 MB", "Received Not known".
    /// Proposed, after the CPU detail's rows ("CPU 9%").
    static func amount(_ title: String, _ amount: String) -> String {
        String(
            localized: "\(title) \(amount)",
            bundle: .module,
            comment: "VoiceOver reading of an amount in an activity table row: the column's title, then the amount."
        )
    }

    /// The depth dial's 16× segment in Activity, which does not offer it yet: its help tag, read by VoiceOver as its
    /// hint. Proposed.
    static let depthNotYet = String(
        localized: "Not available in Activity yet",
        bundle: .module,
        comment: "Help tag of the depth dial's 16× segment, disabled in Activity, which does not offer 16× yet."
    )

    // MARK: The detail strip (B4)

    /// The strip's name for VoiceOver: B4's name for its card (`aria-label`).
    static let strip = String(
        localized: "Selected event",
        bundle: .module,
        comment: "VoiceOver name of the strip under the activity table that details the row selected (B4)."
    )

    /// The strip's field that says who made the connections, and in which project (B4).
    static let fieldWho = String(
        localized: "Who",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: the actor and its project (B4)."
    )

    /// The strip's field that names the program that made the connections (B4).
    static let fieldTool = String(
        localized: "Tool",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: the program that made the connections (B4)."
    )

    /// The strip's field that names where the connections went (B4).
    static let fieldHost = String(
        localized: "Host",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: the host or address reached (B4)."
    )

    /// The strip's field that names the port reached (B4).
    static let fieldPort = String(
        localized: "Port",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: the port reached on the far end (B4)."
    )

    /// The strip's field that says whose account a program runs as, for another account's. Proposed: B4 draws none.
    static let fieldAccount = String(
        localized: "Account",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: whose account the program runs as. Proposed."
    )

    /// The strip's field that says whether the actor reached the destination before (B4).
    static let fieldFirstSeen = String(
        localized: "First seen",
        bundle: .module,
        comment: "Title of a field in the activity table's detail strip: when the actor first reached it (B4)."
    )

    /// "What is this?" beside the strip's Verdict, for a first contact: its name, read by VoiceOver and shown as its
    /// help tag (B4's `aria-label`).
    static let whatIsNew = String(
        localized: "What is New?",
        bundle: .module,
        comment: "Name of the question-mark button beside the Verdict \"New\" in the activity table's detail strip."
    )

    /// What "What is New?" opens: the copy guide's explanation of New (§5, "What is this?" examples).
    static let explainNew = String(
        localized: "The first time this agent has contacted this service. New isn't bad. It's worth a look.",
        bundle: .module,
        comment: "Explanation of the verdict \"New\", opened from the activity table's detail strip (copy guide §5)."
    )

    /// "What is this?" for a row's verdict, or `nil` where it has none (views.md §13.11; a proposal): only for New, of
    /// an agent's row, the one case whose words the copy guide has and the row makes true. The guide's words for Held
    /// say Sight paused the connection before any data left and is waiting for a decision, which a row that reads Held
    /// does not always mean (a hold answered while a connection's latest record still holds it, a hold's verdict with
    /// no hold, and what is known at hold time is still open: design-outcome §7); for New they say "this agent", which
    /// an app is not, and which a bot is not called (copy guide §2; the lead's ruling F1: a bot's words are the
    /// owner's). The other verdicts have no words in the guide yet (the plan's §4).
    static func explanation(_ verdict: ActivityTableRow.Verdict, actor: ActivityLine.Actor) -> ActivityExplanation? {
        guard verdict == .new, actor == .agent else { return nil }
        return ActivityExplanation(name: whatIsNew, text: explainNew)
    }

    // MARK: Gaps

    /// The line for a stretch in which Sight could not see connections, with its two clock times. Proposed: "Sight
    /// wasn't running from 3:25 AM to 7:41 AM." while Sight was not running; "Network visibility was off from … to …."
    /// while the person had it off; for every other cause that is known (a provider that fell behind, a source that
    /// failed, the timeline itself falling behind) "Sight may have missed connections from … to …."; and "Sight wasn't
    /// looking from … to …." while it ran and had not begun to look, and where the cause is not known, since that
    /// claims none. Each says only what is known: that connections could have happened then, not that any did.
    static func gap(_ reason: Observed<GapReason>, from start: String, to end: String) -> String {
        switch reason {
        case .unknown, .known(.notLooking):
            String(
                localized: "Sight wasn't looking from \(start) to \(end).",
                bundle: .module,
                comment: "Line for a stretch before Sight looked, or unseen for a reason not known. Two clock times."
            )
        case .known(.notRunning):
            String(
                localized: "Sight wasn't running from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch in which Sight was not running. The arguments are clock times."
            )
        case .known(.switchedOff):
            String(
                localized: "Network visibility was off from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch with network visibility off. The arguments are clock times."
            )
        case .known(.fellBehind), .known(.sourceFailed), .known(.subscriberFellBehind):
            String(
                localized: "Sight may have missed connections from \(start) to \(end).",
                bundle: .module,
                comment: "Activity line for a stretch Sight could not keep up with. The arguments are clock times."
            )
        }
    }
}
