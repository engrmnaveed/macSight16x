// SPDX-License-Identifier: Apache-2.0

/// What VoiceOver hears of what stands under Glance's strip, and the help tags of what can be cut there
/// (docs/engineering/views.md §16.2). The views attach these and compose nothing themselves, so each is pinned word for
/// word by `GlanceSpokenTests`.
///
/// Every observed name is heard from its plain reading, never from the text as it is drawn.
enum GlanceSpoken {
    /// A row's words, as one element: the name, the project, then what it is doing. Its button is an element of its
    /// own.
    static func row(_ row: GlanceActorRow) -> SpokenElement {
        SpokenElement(label: VitalsText.listing([row.name, row.project, row.line].compactMap { $0?.spoken }))
    }

    /// The button that opens a row, or closes it.
    static func disclosure(_ words: GlanceActorRow.Disclosure, isOpen: Bool) -> SpokenElement {
        SpokenElement(label: (isOpen ? words.hide : words.show).spoken)
    }

    /// The button that opens the list of what else is online, or closes it.
    static func online(isOpen: Bool) -> SpokenElement {
        SpokenElement(label: isOpen ? GlanceText.hideOnline : GlanceText.showOnline)
    }

    /// A place of an open row, as one element: its name, what goes with it, and both amounts in words, since the arrows
    /// are not read. Where neither amount is known none is drawn, and none is said.
    static func place(_ row: GlancePlaceRow) -> SpokenElement {
        let amounts = row.received == nil && row.sent == nil ? nil : row.spokenAmounts
        let parts = [row.title.spoken, row.detail?.spoken, amounts].compactMap(\.self)
        return SpokenElement(label: VitalsText.listing(parts))
    }

    /// A program of the list of what else is online, as one element.
    static func program(_ program: GlanceOnline.Program) -> SpokenElement {
        let mark = program.hasAgentInside ? AgentInsideText.mark : nil
        return SpokenElement(label: VitalsText.listing([program.name.spoken, mark, program.detail].compactMap(\.self)))
    }

    /// The help tag of a row: its name and its project, whole, since the line they share is cut at its end.
    static func help(_ row: GlanceActorRow) -> String {
        VitalsText.listing([row.name, row.project].compactMap { $0?.spoken })
    }

    /// The help tag of a program: its name, whole.
    static func help(_ program: GlanceOnline.Program) -> String {
        program.name.spoken
    }
}
