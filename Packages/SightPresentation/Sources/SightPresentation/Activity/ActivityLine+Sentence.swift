// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

extension ActivityLine {
    /// A line made from a sentence's two readings (views.md §12.3, §13.5): the styled reading's text, with each of its
    /// names' places as offsets in the text's Unicode scalars, to draw; the plain reading's text, for VoiceOver and
    /// anything that copies the line. The places are the reading's own, never found by searching the text; so is the
    /// lead word's ("Stopped:"), which the view draws in the notice's color.
    init(
        id: Identity,
        actor: Actor,
        sentence: Sentence,
        time: Date,
        notice: ConnectionLine.Notice?,
        rowID: Identity? = nil,
        isToTheSecond: Bool = true,
        isGoingOn: Bool = false,
        addresses: ActivityAddresses? = nil
    ) {
        let styled = sentence.reading(.styled)
        self.init(
            id: id,
            actor: actor,
            text: styled.text,
            names: styled.names.map { Self.offsets(of: $0.range, in: styled.text) },
            spoken: sentence.reading(.plain).text,
            time: time,
            lead: styled.lead.map { Self.offsets(of: $0, in: styled.text) },
            notice: notice.map(Notice.init),
            rowID: rowID,
            isToTheSecond: isToTheSecond,
            isGoingOn: isGoingOn,
            addresses: addresses
        )
    }

    /// A range of a text as offsets in its Unicode scalars. A name's range falls on character boundaries, so on scalar
    /// boundaries too.
    static func offsets(of range: Range<String.Index>, in text: String) -> Range<Int> {
        let scalars = text.unicodeScalars
        let lower = scalars.distance(from: scalars.startIndex, to: range.lowerBound)
        return lower ..< lower + scalars.distance(from: range.lowerBound, to: range.upperBound)
    }
}

extension ActivityLine.Notice {
    /// The notice a timeline line carries, as the view draws and filters it.
    init(_ notice: ConnectionLine.Notice) {
        switch notice {
        case .new: self = .new
        case .held: self = .held
        case .stopped: self = .stopped
        }
    }
}

extension ActivityLine.Actor {
    /// The mark of what a subject's name calls it (`Subject.shownKind`, never the subject's kind alone): an agent's and
    /// a bot's are their own, macOS's a gear, and every other kind, a possible agent included, the neutral glyph with
    /// no accent, since it is not an agent until the person says so.
    init(_ kind: Subject.Kind) {
        switch kind {
        case .agent: self = .agent
        case .bot: self = .bot
        case .system: self = .system
        case .app, .possibleAgent, .program, .notKnown: self = .other
        }
    }
}
