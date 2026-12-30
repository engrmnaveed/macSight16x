// SPDX-License-Identifier: Apache-2.0

import Foundation
import SwiftUI

/// What VoiceOver reads for the Agents list (views.md §14.4). The views attach these and compose nothing themselves, so
/// each is pinned word for word by `AgentsSpokenTests`.
///
/// A row's label is its cells' plain readings in the order the cells are drawn, so a project named "Idle 3 h" is
/// quoted by the name rules where the reading needs it and cannot be heard as a state. A cell that is not drawn is not
/// read, and a cell that is drawn is: the tile, the glyphs and the sparkline are hidden, since the words say what they
/// show.
enum AgentsSpoken {
    /// An agent's or a bot's row, as one element: its name, its state, then the middle cell's lines (the project, the
    /// totals, why they count no places, the exposure), then, where the scope column is drawn, the scope's name and
    /// second line.
    static func row(_ row: AgentRow, showsScope: Bool) -> SpokenElement {
        var parts = [row.name.spoken]
        parts += [row.state].compactMap { $0?.spoken }
        parts += row.middle.map(\.words.spoken)
        if showsScope, let scope = row.scope {
            parts += [scope.name.spoken, scope.line.spoken]
        }
        return SpokenElement(label: VitalsText.listing(parts))
    }

    /// A possible agent's row, as one element: its name, its chip's word and what Sight saw. The button beside it is an
    /// element of its own.
    static func possibleAgent(_ row: AgentRow) -> SpokenElement {
        let parts = [row.name.spoken, AgentsText.possibleAgent] + [row.state].compactMap { $0?.spoken }
        return SpokenElement(label: VitalsText.listing(parts))
    }

    /// The help tag of a row: its name and, where it has one, its project, each whole as its plain reading, since a
    /// name and a project are cut at their end and a cut name can be the only thing that tells two rows apart (the
    /// lead's close-out, P3). Never the styled reading. The view gives it as `Text(verbatim:)`, so observed text is
    /// never read as a format or a key.
    static func help(_ row: AgentRow) -> String {
        VitalsText.listing([row.name.spoken] + [row.project].compactMap { $0?.spoken })
    }

    /// The help tag of an app's entry in an open Apps row: its name, whole.
    static func help(_ entry: AgentsGroup.Entry) -> String {
        entry.name.spoken
    }

    /// The crowded form's card: "Agents and bots, filtered" only while a filter is in force, "Agents and bots"
    /// otherwise (the lead's ruling G7).
    static func crowdCard(_ crowd: AgentsCrowd) -> String {
        crowd.filter == nil ? AgentsText.list : AgentsText.crowd
    }

    /// Pause, as a button of its own that names its row (the lead's ruling G8): four "Pause" buttons are told apart in
    /// the rotor, two sessions of one agent by their projects. The label is Sight's word, the row's plain name and,
    /// where it has one, its project, listed as everywhere else, never a sentence the view builds around observed text.
    static func pause(_ row: AgentRow) -> SpokenElement {
        let parts = [AgentsText.pause, row.name.spoken] + [row.project].compactMap { $0?.spoken }
        return SpokenElement(label: VitalsText.listing(parts))
    }

    /// "Tell Sight what this is", as a button of its own that names its row (the lead's ruling G8).
    static func classify(_ row: AgentRow) -> SpokenElement {
        SpokenElement(label: VitalsText.listing([AgentsText.classify, row.name.spoken]))
    }

    /// A compact row of the crowded form, as one element: its name, its project, its state and what it sent. The
    /// chip's word is read for a possible agent.
    static func compact(_ row: AgentRow) -> SpokenElement {
        var parts = [row.name.spoken]
        if row.kind == .possibleAgent {
            parts.append(AgentsText.possibleAgent)
        }
        parts += [row.project, row.state, row.sent].compactMap { $0?.spoken }
        return SpokenElement(label: VitalsText.listing(parts))
    }

    /// A disclosure row, as one element: its title, then its summary and, when it opens, whether it is open.
    static func disclosure(_ group: AgentsGroup, isOpen: Bool) -> SpokenElement {
        let state = group.isExpandable ? [isOpen ? AgentsText.expanded : AgentsText.collapsed] : []
        return SpokenElement(label: group.title, value: VitalsText.listing([group.summary] + state))
    }

    /// An entry of an open Apps row, as one element: the app's name, then what it did.
    static func entry(_ entry: AgentsGroup.Entry) -> SpokenElement {
        SpokenElement(label: VitalsText.listing([entry.name.spoken, entry.detail.spoken]))
    }

    /// An app with an agent inside, as one element: its name, the mark's words, which agents run in it and what it did.
    static func markedApp(_ app: AgentsMarkedApps.App) -> SpokenElement {
        SpokenElement(label: VitalsText.listing([
            app.name.spoken, AgentInsideText.mark, app.inside.spoken, app.detail.spoken,
        ]))
    }

    /// A group header of the crowded form, a heading that is also a button: its title, then how many of the whole it
    /// holds and whether it is open.
    static func groupHeader(_ group: AgentsCrowd.Group, isOpen: Bool) -> SpokenElement {
        SpokenElement(
            label: group.title,
            value: VitalsText.listing([group.count, isOpen ? AgentsText.expanded : AgentsText.collapsed])
        )
    }

    /// The count line of the crowded form with the filter in force: "28 of 46 agents and bots".
    static func count(_ crowd: AgentsCrowd) -> SpokenElement {
        SpokenElement(label: crowd.count)
    }

    /// The filter's field: its name, and the text in force.
    static func filter(_ text: String) -> SpokenElement {
        SpokenElement(label: AgentsText.filter, value: text)
    }

    /// The Unavailable card, as one element: its title, then its detail, two sentences read one after the other.
    static func unavailable(_ words: AgentsUnavailable) -> SpokenElement {
        SpokenElement(label: ([words.title] + [words.detail].compactMap(\.self)).joined(separator: " "))
    }
}
