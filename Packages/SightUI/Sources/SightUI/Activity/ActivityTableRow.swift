// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One row of the activity table at 4× (B4; docs/engineering/views.md §13.10): one burst's time, actor, what happened,
/// destination, amounts and verdict, as `SightExplain`'s `ConnectionRow` and the connection templates made them, and
/// what its detail strip shows while it is selected (§13.11).
///
/// `SightUI` words nothing: `SightPresentation` makes each row once, off the main actor, and again only when its
/// burst's value changes. Every word and number of a cell is given; the view draws them as they are and decides no
/// word. Each cell keeps its styled and plain readings (`ActivityCellText`), so names are drawn in their style from the
/// readings' places and VoiceOver reads the plain words. Amounts and the verdict carry what a sort compares beside
/// their words, so nothing is read back from a cell's text.
///
/// Printing one shows its identifier, never its words.
public struct ActivityTableRow: Sendable, Hashable, Identifiable {
    /// What the policy did with the row's connections (`SightExplain`'s `VerdictWord`), which picks the verdict chip's
    /// tone and glyph, and orders the column by strictness.
    public enum Verdict: Sendable, Hashable, CaseIterable {
        case inScope
        case allowed
        case new
        case noted
        case held
        case heldAnswerNotKnown
        case stopped
        case stoppedByYou
        case notAConnection
        case notDecided

        /// How strict the verdict is, for the column's order: nothing to decide, then nothing decided, the passes, a
        /// note, a hold and a stop (views.md §13.10; a proposal). Verdicts of one strictness are ordered by time.
        var strictness: Int {
            switch self {
            case .notAConnection: 0
            case .notDecided: 1
            case .allowed: 2
            case .inScope: 3
            case .new, .noted: 4
            case .held, .heldAnswerNotKnown: 5
            case .stopped, .stoppedByYou: 6
            }
        }
    }

    /// The row's identity while the table is shown: its burst, which no other row has. A selection holds it.
    public let id: ActivityLine.Identity

    /// Whose row it is, as the mark beside the actor shows it.
    public let actor: ActivityLine.Actor

    /// The time the row shows, as the timeline's line of the same burst shows it.
    public let time: Date

    /// Whether `time` is right to the second. Where it is not, the Time column leaves the seconds out.
    public let isToTheSecond: Bool

    /// What makes the row worth a look, which the chips filter by, as at 1×.
    public let notice: ActivityLine.Notice?

    /// The Actor column: the actor as the 1× sentence names it.
    public let who: ActivityCellText

    /// The What happened column: the row's phrase.
    public let what: ActivityCellText

    /// The Destination column's title.
    public let destination: ActivityCellText

    /// The host or address beneath the destination's title, in `data-small`, or `nil`.
    public let destinationDetail: ActivityCellText?

    /// The Sent column.
    public let sent: ActivityAmount

    /// The Received column.
    public let received: ActivityAmount

    /// The Verdict column: what the policy did.
    public let verdict: Verdict

    /// The verdict's words.
    public let verdictText: String

    /// What the detail strip shows while the row is selected (views.md §13.11).
    public let detail: ActivityDetail

    /// Makes a row.
    public init(
        id: ActivityLine.Identity,
        actor: ActivityLine.Actor,
        time: Date,
        notice: ActivityLine.Notice?,
        who: ActivityCellText,
        what: ActivityCellText,
        destination: ActivityCellText,
        destinationDetail: ActivityCellText?,
        sent: ActivityAmount,
        received: ActivityAmount,
        verdict: Verdict,
        verdictText: String,
        detail: ActivityDetail,
        isToTheSecond: Bool = true
    ) {
        self.id = id
        self.actor = actor
        self.time = time
        self.isToTheSecond = isToTheSecond
        self.notice = notice
        self.who = who
        self.what = what
        self.destination = destination
        self.destinationDetail = destinationDetail
        self.sent = sent
        self.received = received
        self.verdict = verdict
        self.verdictText = verdictText
        self.detail = detail
    }

    /// Whether the row is a connection's. An event that is not one (a session start, the read of a secret file) has
    /// "—" for a destination and for its amounts, "Not a connection" for its verdict, and a strip with Who and its
    /// sentence alone (views.md §13.12).
    public var isConnection: Bool {
        verdict != .notAConnection
    }

    /// The time as the Time column shows it, through the formatter: the clock time with its seconds ("10:01:12 AM"),
    /// or without them where it is not right to the second ("9:12 AM").
    public func shownTime(formatter: SightFormatter) -> String {
        isToTheSecond ? formatter.clockTimeWithSeconds(time) : formatter.clockTime(time)
    }

    /// The day the row falls on, beneath its time, when it is not the day of `now` ("Yesterday", "Nov 29"), so that
    /// another day reads as another day; `nil` on the day of `now`.
    public func shownDay(now: Date, formatter: SightFormatter) -> String? {
        formatter.calendar.isDate(time, inSameDayAs: now) ? nil : formatter.day(time, now: now)
    }
}

/// A Sent or Received cell of the 4× table (`SightExplain`'s `AmountCell`): its words, what they say of the amount,
/// and the number they show, which a sort compares.
public struct ActivityAmount: Sendable, Hashable {
    /// What the words say of the amount.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case exact
        case atLeast
        case notKnownYet
        case notKnown
        /// An event that is not a connection has no amount to say: "—" (B4). Never read as an amount not known, and
        /// never as 0.
        case noValue
    }

    /// What the words say of the amount.
    public let kind: Kind

    /// The cell's words: "2.1 MB", "0 of 1.2 MB" for a held upload of which nothing left, "At least 1.2 MB",
    /// "Not known yet", "Not known", "—".
    public let text: String

    /// The amount in bytes that was sent or received, 0 for "0 of 1.2 MB", or `nil` when it is not known.
    public let bytes: UInt64?

    /// Makes an amount cell.
    public init(kind: Kind, text: String, bytes: UInt64?) {
        self.kind = kind
        self.text = text
        self.bytes = bytes
    }
}

extension ActivityTableRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The identifier only. The words are never printed.
    public var description: String {
        "row \(id.rawValue)"
    }

    /// The identifier only. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a row does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
