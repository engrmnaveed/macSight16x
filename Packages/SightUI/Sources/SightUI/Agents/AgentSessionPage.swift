// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// One agent's session, or one bot's day, as its page draws it at 1× (B7; docs/engineering/views.md §14.8): who it is,
/// one sentence that sums it up, what it did over time, and who it talked to.
///
/// `SightUI` words nothing that is about the session and works nothing out from connections: every sentence, name and
/// amount arrives made, off the main actor, and the view draws it. What a page does not have is `nil`, and nothing is
/// drawn in its place.
public struct AgentSessionPage: Sendable, Hashable, Identifiable {
    /// The session's identity, the one its row in the list has. Another identity is another page, which starts with its
    /// ledger folded.
    public let id: AgentRow.Identity

    /// Who the page is about.
    public let header: AgentSessionHeader

    /// The line right under the header where the session could not be read again and the page stands as it was last
    /// read ("Sight couldn't read this session again. This is how it was at 10:02 AM."), or `nil`. It is above the
    /// sentence because it is about everything on the page. It names no observed text, so it is a plain string.
    public let notReadAgain: String?

    /// The sentence under the header, or `nil` while there is nothing to sum up.
    public let summary: AgentSessionSummary?

    /// The line under the sentence that says why the page's figures are the least there may have been ("Sight has read
    /// connections only through 09:59, …"), or `nil`. It names no observed text, so it is a plain string.
    public let notice: String?

    /// What happened over time, or `nil` where there is no span to draw.
    public let timeline: AgentSessionTimeline?

    /// Who it talked to, or `nil` where connections cannot be shown.
    public let ledger: AgentSessionLedger?

    /// Makes a page. `notReadAgain` and `notice` have no default, so that nobody makes a page without saying whether it
    /// has the line: one left out by mistake would leave an old page read as the present, or "at least" with no reason
    /// beside it, and nothing would show that.
    public init(
        id: AgentRow.Identity,
        header: AgentSessionHeader,
        notReadAgain: String?,
        summary: AgentSessionSummary? = nil,
        notice: String?,
        timeline: AgentSessionTimeline? = nil,
        ledger: AgentSessionLedger? = nil
    ) {
        self.id = id
        self.header = header
        self.notReadAgain = notReadAgain
        self.summary = summary
        self.notice = notice
        self.timeline = timeline
        self.ledger = ledger
    }
}

/// Who a session's page is about (B7): the tile, the name with its chip, and the project beside the state.
public struct AgentSessionHeader: Sendable, Hashable {
    /// What the actor is. A possible agent has no session, so there is no case for one.
    public enum Kind: Sendable, Hashable, CaseIterable {
        case agent
        case bot
    }

    /// Whether it is an agent or a bot, which picks the tile and the chip.
    public let kind: Kind

    /// The actor's name.
    public let name: AgentWords

    /// The project it works in and the app it runs inside where that is known ("acme-api · Inside Terminal"), or `nil`:
    /// a bot has none.
    public let project: AgentWords?

    /// What it is doing: "Working for 50 min", "Always on · 19 days".
    public let state: AgentWords

    /// Makes a header.
    public init(kind: Kind, name: AgentWords, project: AgentWords? = nil, state: AgentWords) {
        self.kind = kind
        self.name = name
        self.project = project
        self.state = state
    }
}

/// The sentence that sums a session up (B7: "In this session Claude Code talked to 14 services (2 new), …"): the styled
/// reading's text with each name set apart from its place, and the plain reading's text for VoiceOver.
///
/// It is `AgentWords` for one sentence in `heading`, a type no cell of the list is set in. As there, a name is drawn
/// from the place the reading gives, never found by searching, and the text is never read as a key or as Markdown.
/// Printing one shows nothing of its words.
public struct AgentSessionSummary: Sendable, Hashable {
    /// The sentence as drawn, each name in the name's style.
    public let text: AttributedString

    /// The sentence as VoiceOver reads it: the plain reading's text.
    public let spoken: String

    /// Makes the sentence, building the drawn text once.
    ///
    /// - Parameters:
    ///   - text: The styled reading's text.
    ///   - names: Where each name stands in `text`, as offsets in its Unicode scalars, in the order of the text. A
    ///     range that is empty, runs past the text, or starts before the end of the one before is left out.
    ///   - spoken: The plain reading's text.
    public init(text: String, names: [Range<Int>], spoken: String) {
        let kept = ActivityLine.kept(names, scalarCount: text.unicodeScalars.count)
        self.text = ActivityLine.drawn(text, names: kept, lead: nil, nameFont: Self.nameFont)
        self.spoken = spoken
    }

    /// A name in the sentence: `heading` at weight 700. `heading` is at 600 already, the weight that sets a name apart
    /// everywhere else, so the name takes the next one. No token pairs the two (views.md §14.8).
    static let nameFont = TypeStyle.heading.font.weight(TypeStyle.Weight.bold.fontWeight)
}

extension AgentSessionSummary: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "<summary>"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a page does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
