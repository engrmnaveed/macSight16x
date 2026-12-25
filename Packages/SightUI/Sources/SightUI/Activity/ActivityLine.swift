// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

/// One line of the activity timeline as the view draws it (B3; docs/engineering/views.md §13.5): who acted, the
/// sentence with every name set apart, the sentence as VoiceOver reads it, and the time the line shows.
///
/// `SightUI` words nothing: `SightPresentation` makes each line once, off the main actor, from the two readings of a
/// sentence `SightExplain` made (views.md §12.3), and the view only draws what it is given. The sentence's text is the
/// styled reading's, every name of which is drawn in `ActivityStyle.name`, from the places the reading gives as
/// offsets, never found by searching the text. It is shown as it is, never read as a localized key or as Markdown: a
/// name is untrusted text (CLAUDE.md, hard rule 4).
///
/// Printing one shows its identifier, never its sentence.
public struct ActivityLine: Sendable, Hashable, Identifiable {
    /// A line's identity while the timeline is shown: the first burst behind it, or the event that is not a connection
    /// it tells (views.md §13.12), which no other line has.
    public struct Identity: Sendable, Hashable, Comparable, CustomStringConvertible {
        /// The number that identifies the line.
        public let rawValue: UInt64

        /// Makes an identifier.
        public init(_ rawValue: UInt64) {
            self.rawValue = rawValue
        }

        public static func < (lhs: Identity, rhs: Identity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public var description: String {
            "line \(rawValue)"
        }
    }

    /// What the actor's mark shows (design system §7): the accent and a badge for an agent or a bot, a gear for macOS,
    /// and a neutral glyph for anything else until app icons are drawn (M2-12).
    public enum Actor: Sendable, Hashable, CaseIterable {
        /// Software that acts for a person: the accent and a four-point spark badge.
        case agent
        /// An agent that runs on its own: the accent and a loop badge.
        case bot
        /// macOS itself: a gear.
        case system
        /// An app, a program, a possible agent, or an actor not known: the neutral glyph, no accent.
        case other
    }

    /// What makes a line worth a look (`SightExplain`'s `ConnectionLine.Notice`), which its lead word says in color
    /// with its glyph (B3) and which the chips filter by (`ActivityFilter`).
    public enum Notice: Sendable, Hashable, CaseIterable {
        /// The first time Sight saw the actor contact the destination: "New:".
        case new
        /// Held, waiting for the person or answered with a way through: "Held:".
        case held
        /// Stopped, or held and then kept stopped: "Stopped:".
        case stopped
    }

    /// The line's identity.
    public let id: Identity

    /// Which line of the day it is, whatever joins it. A line that stands for several connections can take in one that
    /// opened before its first, and `id` is then another; this stays, so that its row keeps its place and a line the
    /// person opened stays open.
    public let rowID: Identity

    /// Whose line it is, as the mark shows it.
    public let actor: Actor

    /// The sentence as drawn: the styled reading's text, each name in `ActivityStyle.name`.
    public let text: AttributedString

    /// The sentence as VoiceOver reads it, and as anything that copies the line takes it: the plain reading's text.
    public let spoken: String

    /// The time the line shows.
    public let time: Date

    /// Whether `time` is right to the second. Where Sight only looks at intervals a session's start is not, and then
    /// the line says no age in seconds.
    public let isToTheSecond: Bool

    /// Whether the line tells of what is connected now, which an hour of a long day never puts away (`ActivityOpened`).
    public let isGoingOn: Bool

    /// The addresses the line stands for, which it opens to, or `nil` for a line that names what it is about.
    public let addresses: ActivityAddresses?

    /// What makes the line worth a look, or `nil`.
    public let notice: Notice?

    /// Whether the drawn text starts with a lead word in the notice's style, so the row draws the notice's glyph
    /// before it.
    public let hasLead: Bool

    /// Makes a line, building its drawn text once. It is isolated to no actor, so a line is made where it is worded.
    ///
    /// - Parameters:
    ///   - id: The line's identity.
    ///   - actor: Whose line it is.
    ///   - text: The styled reading's text.
    ///   - names: Where each name stands in `text`, as offsets in its Unicode scalars, in the order of the text. A
    ///     range that is empty, runs past the text, or starts before the end of the range before it is left out, so
    ///     the ranges given cannot overlap or run outside the text; `SightExplain`'s readings never give one.
    ///   - spoken: The plain reading's text.
    ///   - time: The time the line shows.
    ///   - lead: Where the lead word stands in `text` ("Stopped:"), as offsets in its Unicode scalars, or `nil`. It is
    ///     drawn in the notice's style (`ActivityLead`) only with a notice, and only when it is not empty, starts the
    ///     text and ends before the first name.
    ///   - notice: What makes the line worth a look, or `nil`.
    ///   - rowID: Which line of the day it is, whatever joins it, or `nil` where that is `id`.
    ///   - isToTheSecond: Whether `time` is right to the second.
    ///   - isGoingOn: Whether the line tells of what is connected now.
    ///   - addresses: The addresses the line stands for, or `nil`.
    public init(
        id: Identity,
        actor: Actor,
        text: String,
        names: [Range<Int>],
        spoken: String,
        time: Date,
        lead: Range<Int>? = nil,
        notice: Notice? = nil,
        rowID: Identity? = nil,
        isToTheSecond: Bool = true,
        isGoingOn: Bool = false,
        addresses: ActivityAddresses? = nil
    ) {
        self.id = id
        self.rowID = rowID ?? id
        self.actor = actor
        self.spoken = spoken
        self.time = time
        self.isToTheSecond = isToTheSecond
        self.isGoingOn = isGoingOn
        self.addresses = addresses
        self.notice = notice
        let kept = Self.kept(names, scalarCount: text.unicodeScalars.count)
        let shown = notice.flatMap { notice in
            Self.keptLead(lead, names: kept, scalarCount: text.unicodeScalars.count).map { ($0, notice) }
        }
        hasLead = shown != nil
        self.text = Self.drawn(text, names: kept, lead: shown)
    }

    /// The ranges that are kept: each non-empty, inside the text, and starting at or after the end of the one before.
    static func kept(_ names: [Range<Int>], scalarCount: Int) -> [Range<Int>] {
        var kept: [Range<Int>] = []
        for name in names where !name.isEmpty && name.lowerBound >= (kept.last?.upperBound ?? 0)
            && name.upperBound <= scalarCount
        {
            kept.append(name)
        }
        return kept
    }

    /// The lead's range when it is drawn: not empty, at the start of the text, inside it, and before the first name.
    static func keptLead(_ lead: Range<Int>?, names: [Range<Int>], scalarCount: Int) -> Range<Int>? {
        guard let lead, !lead.isEmpty, lead.lowerBound == 0, lead.upperBound <= scalarCount,
              lead.upperBound <= names.first?.lowerBound ?? scalarCount
        else { return nil }
        return lead
    }

    /// The text with the lead's run in the notice's style and color, and each name's run in the name's style, marked
    /// with its place among the names. `nameFont` is the font a name takes: `ActivityStyle.name`'s in a sentence, or a
    /// cell's name font in the 4× table (`ActivityStyle.nameFont(_:)`).
    static func drawn(
        _ text: String,
        names: [Range<Int>],
        lead: (Range<Int>, Notice)?,
        nameFont: Font = ActivityStyle.name.font
    ) -> AttributedString {
        var drawn = AttributedString(text)
        let scalars = drawn.unicodeScalars
        if let (range, notice) = lead {
            let upper = scalars.index(scalars.startIndex, offsetBy: range.upperBound)
            drawn[scalars.startIndex ..< upper].font = ActivityLead.style.font
            drawn[scalars.startIndex ..< upper].foregroundColor = ActivityLead.color(notice)
            drawn[scalars.startIndex ..< upper][ActivityLeadRun.self] = notice
        }
        for (place, name) in names.enumerated() {
            let lower = scalars.index(scalars.startIndex, offsetBy: name.lowerBound)
            let upper = scalars.index(lower, offsetBy: name.count)
            drawn[lower ..< upper].font = nameFont
            drawn[lower ..< upper][ActivityNameRun.self] = place
        }
        return drawn
    }

    /// The time as the line shows it and VoiceOver reads it: "4 min ago" within the hour, the clock time before
    /// (copy guide §7, `SightFormatter.timestamp`). One that is not right to the second reads "Just now" for its whole
    /// first minute, where the formatter would count its seconds.
    public func shownTime(now: Date, formatter: SightFormatter) -> String {
        let isSeconds = (0 ..< 60).contains(now.timeIntervalSince(time))
        return formatter.timestamp(isToTheSecond || !isSeconds ? time : now, now: now)
    }
}

/// Marks the lead word's run in a line's drawn text with its notice, so a test can find the run without reading the
/// text.
enum ActivityLeadRun: AttributedStringKey {
    typealias Value = ActivityLine.Notice
    static let name = "sight.activity.lead"
}

/// Marks a name's run in a line's drawn text with the name's place among the line's names, so that two names never
/// run together and a test can find each name's run without reading the text.
enum ActivityNameRun: AttributedStringKey {
    typealias Value = Int
    static let name = "sight.activity.name"
}

extension ActivityLine: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The identifier only. The sentence is never printed.
    public var description: String {
        id.description
    }

    /// The identifier only. The sentence is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a line does not print its sentence.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
