// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What VoiceOver reads for the connections list and the connection inspector (views.md §15.8). The views attach these
/// and compose nothing themselves, so each is pinned word for word by `ConnectionsSpokenTests`. Every name is read
/// from its plain reading.
enum ConnectionsSpoken {
    /// A connection's row, as one element: its time, its day when it is not today, the far end and the verdict
    /// ("9:40:07 AM, files.drop.example, Stopped by you"), whether or not the row has room to draw the far end.
    static func row(_ item: ConnectionListItem, now: Date, formatter: SightFormatter) -> SpokenElement {
        let time = [item.shownTime(formatter: formatter), item.shownDay(now: now, formatter: formatter)]
        let rest = [item.remote.spoken, item.verdictText]
        return SpokenElement(label: VitalsText.listing(time.compactMap(\.self) + rest))
    }

    /// The help tag of a row that has no room for the far end, over the whole row and its glyph: the far end and the
    /// verdict ("files.drop.example, Stopped by you").
    static func narrowTag(_ item: ConnectionListItem) -> String {
        VitalsText.listing([item.remote.spoken, item.verdictText])
    }

    /// The path diagram, as one element: its nodes from the actor to the address, each with the line beneath it, and
    /// the verdict where the diagram has it, before the address.
    static func path(_ path: ConnectionPath) -> SpokenElement {
        let before = [path.actor, path.process, path.host].compactMap(\.self).flatMap(words(of:))
        return SpokenElement(
            label: ConnectionsText.path,
            value: VitalsText.listing(before + [path.verdictText] + words(of: path.address))
        )
    }

    /// A fact, as one element: its label, then every line of its value with the note under it ("Sent", "0 bytes of
    /// 1.2 MB, The upload never left this Mac.").
    static func fact(_ fact: InspectedFact) -> SpokenElement {
        let lines = fact.lines.flatMap { [$0.text.spoken, $0.note?.spoken].compactMap(\.self) }
        return SpokenElement(label: fact.label, value: VitalsText.listing(lines + [kind(fact.mark)].compactMap(\.self)))
    }

    /// The word of a mark that has one: the chip's. The dashed circle has none, since "Unrecognized" is the value.
    static func kind(_ mark: InspectedFact.Mark?) -> String? {
        switch mark {
        case .agent: ConnectionsText.agent
        case .bot: ConnectionsText.bot
        case .unrecognized, nil: nil
        }
    }

    private static func words(of node: ConnectionPath.Node) -> [String] {
        [node.title.spoken, node.caption?.spoken].compactMap(\.self)
    }
}
