// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of a session's page, in US English, the base localization. What is said of the session itself (the
/// sentence, the state, the totals, a row's words) arrives made; these are the view's own, and those that depend on
/// how the timeline came out (its scales). Each one the frame or the copy guide does not fix is a proposal, listed in
/// views.md §14.8. Each is a whole string with its own comment. An argument is always a figure or a time as the
/// formatter wrote it, never a name (CLAUDE.md, hard rule 4).
enum SessionText {
    // MARK: The header (B7)

    /// An agent's chip (B7).
    static let agent = String(
        localized: "Agent",
        bundle: .module,
        comment: "Chip beside an agent's name on its session's page (B7)."
    )

    /// A bot's chip. Proposed, after the agent's.
    static let bot = String(
        localized: "Bot",
        bundle: .module,
        comment: "Chip beside a bot's name on its page (B7)."
    )

    /// Between the project and the state (B7: "acme-api · Working for 50 min"). Punctuation, the same in every
    /// language.
    static let separator = " · "

    // MARK: The timeline (B7)

    /// The timeline's title (B7).
    static let timeline = String(
        localized: "Timeline",
        bundle: .module,
        comment: "Title of the timeline on a session's page (B7)."
    )

    /// The timeline's card (B7: `aria-label="Session timeline"`).
    static let timelineCard = String(
        localized: "Session timeline",
        bundle: .module,
        comment: "VoiceOver name of the timeline card on a session's page (B7)."
    )

    /// The lanes' names (B7).
    static let commands = String(
        localized: "Commands",
        bundle: .module,
        comment: "Name of the timeline lane that shows how densely commands ran (B7)."
    )
    static let network = String(
        localized: "Network",
        bundle: .module,
        comment: "Name of the timeline lane that shows how much data moved (B7)."
    )
    static let files = String(
        localized: "Files",
        bundle: .module,
        comment: "Name of the timeline lane that shows sensitive files read (B7)."
    )

    /// The end of the axis while the session runs (B7: "10:02, now").
    static func now(_ time: String) -> String {
        String(
            localized: "\(time), now",
            bundle: .module,
            comment: "The time at the end of a session's timeline, which is the present. The argument is a clock time."
        )
    }

    /// A mark's word (B7: "New", "Stopped"; copy guide §5, status words).
    static func mark(_ notice: ActivityLine.Notice) -> String {
        switch notice {
        case .new:
            String(
                localized: "New",
                bundle: .module,
                comment: "Mark on a session's timeline where it contacted something for the first time (B7)."
            )
        case .held:
            String(
                localized: "Held",
                bundle: .module,
                comment: "Mark on a session's timeline where something was held for the person's decision (B7)."
            )
        case .stopped:
            String(
                localized: "Stopped",
                bundle: .module,
                comment: "Mark on a session's timeline where something was stopped (B7)."
            )
        }
    }

    /// The word of several marks of a kind that are too close to draw apart. Proposed, after "14 services, 2 new".
    static func marks(_ notice: ActivityLine.Notice, count: String) -> String {
        switch notice {
        case .new:
            String(
                localized: "\(count) new",
                bundle: .module,
                comment: "Mark for several first contacts close together on a timeline. The argument is a count."
            )
        case .held:
            String(
                localized: "\(count) held",
                bundle: .module,
                comment: "Mark standing for several holds close together on a timeline. The argument is a count."
            )
        case .stopped:
            String(
                localized: "\(count) stopped",
                bundle: .module,
                comment: "Mark standing for several stops close together on a timeline. The argument is a count."
            )
        }
    }

    /// The words of several reads that are too close to draw apart. Proposed, after B7's "1 sensitive read".
    static func reads(_ count: String) -> String {
        String(
            localized: "\(count) sensitive reads",
            bundle: .module,
            comment: "Mark for several reads of sensitive files close together. The argument is a count above 1."
        )
    }

    // MARK: The scales

    /// What a line of the Commands lane stands for. Proposed, two strings: one command, or up to so many.
    static func perLine(_ count: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "Each line is \(count) command.",
                bundle: .module,
                comment: "Under a session's timeline: the scale of the Commands lane. The argument is the number 1."
            )
            : String(
                localized: "Each line is up to \(count) commands.",
                bundle: .module,
                comment: "Under a session's timeline: the scale of the Commands lane. The argument is a count above 1."
            )
    }

    /// What the tallest bar of the Network lane stands for, which every other is in proportion to. Proposed.
    static func tallestBar(_ amount: String, isAtLeast: Bool) -> String {
        isAtLeast
            ? String(
                localized: "The tallest bar is at least \(amount).",
                bundle: .module,
                comment: "Scale of a timeline's Network lane when some data was not counted. The argument is an amount."
            )
            : String(
                localized: "The tallest bar is \(amount).",
                bundle: .module,
                comment: "Scale of a timeline's Network lane. The argument is an amount of data."
            )
    }

    /// What the bars count where nothing says how much data moved, and what the tallest stands for. Proposed.
    static func tallestCount(_ count: String, isAtLeast: Bool) -> String {
        isAtLeast
            ? String(
                localized: "Each bar is how many connections Sight saw. The tallest is at least \(count).",
                bundle: .module,
                comment: "Scale of a timeline's Network lane where data isn't counted and some time was not seen."
            )
            : String(
                localized: "Each bar is how many connections Sight saw. The tallest is \(count).",
                bundle: .module,
                comment: "Scale of a timeline's Network lane where data isn't counted. The argument is a count."
            )
    }

    /// Said when a bar other than the tallest stands for a lower bound, of what the lane's bars are. Proposed.
    static func lowerBounds(of measure: AgentSessionTimeline.Measure) -> String {
        switch measure {
        case .data:
            String(
                localized: "Some amounts are at least what is drawn.",
                bundle: .module,
                comment: "Under a session's timeline, when some of the data behind some bars was not counted."
            )
        case .connections:
            String(
                localized: "Some counts are at least what is drawn.",
                bundle: .module,
                comment: "Under a session's timeline of connections, when some behind some bars may have been missed."
            )
        }
    }

    /// Said when a count or an amount is not known. Proposed.
    static let unknown = String(
        localized: "Where a figure isn't known, nothing is drawn.",
        bundle: .module,
        comment: "Under a session's timeline, when a count of commands or an amount of data is not known."
    )

    // MARK: For VoiceOver

    /// The most data that moved in one slice, and when: what the bars show at a glance. Proposed.
    static func mostData(_ amount: String, at time: String, isAtLeast: Bool) -> String {
        isAtLeast
            ? String(
                localized: "Most at once: at least \(amount), at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane, some data not counted: an amount, then a clock time."
            )
            : String(
                localized: "Most at once: \(amount), at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane, the most data at once: an amount, then a clock time."
            )
    }

    /// The most connections seen in one slice, and when, where nothing says how much data moved: what Sight saw, and
    /// never how busy the session was. Proposed, four strings: one connection or several, each as it is or as the least
    /// there were.
    static func mostSeen(_ count: String, isOne: Bool, at time: String, isAtLeast: Bool) -> String {
        switch (isOne, isAtLeast) {
        case (true, false):
            String(
                localized: "Most seen: \(count) connection, at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane where data isn't counted: the number 1, then a time."
            )
        case (false, false):
            String(
                localized: "Most seen: \(count) connections, at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane where data isn't counted: a count, then a clock time."
            )
        case (true, true):
            String(
                localized: "Most seen: at least \(count) connection, at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane, not all seen: the number 1, then a clock time."
            )
        case (false, true):
            String(
                localized: "Most seen: at least \(count) connections, at \(time)",
                bundle: .module,
                comment: "VoiceOver, a timeline's Network lane, not all seen: a count, then a clock time."
            )
        }
    }

    /// A time on another day than the timeline's end, as "9:40 AM, yesterday" or "9:40 AM, Dec 9". Proposed.
    static func time(_ time: String, on day: String) -> String {
        String(
            localized: "\(time), \(day)",
            bundle: .module,
            comment: "VoiceOver, when something on a session's timeline was: a clock time, then 'yesterday' or a date."
        )
    }

    /// How many marks or reads a lane's reading leaves out. Proposed.
    static func moreEvents(_ count: String) -> String {
        String(
            localized: "And \(count) more",
            bundle: .module,
            comment: "VoiceOver, ends a lane's reading that has more marks than are read. The argument is a count."
        )
    }

    // MARK: The ledger (B7)

    /// The ledger's title, and its card's name: B7's, or on a day whose sources only see that a connection is open one
    /// that says no more than that. The second is proposed.
    static func title(_ title: AgentSessionLedger.Title) -> String {
        switch title {
        case .talkedTo:
            String(
                localized: "Talked to",
                bundle: .module,
                comment: "Title of the list of services and addresses a session talked to (B7)."
            )
        case .connectedTo:
            String(
                localized: "Connected to",
                bundle: .module,
                comment: "Title of the list of addresses a session was connected to, where Sight sees no data move."
            )
        }
    }
}
