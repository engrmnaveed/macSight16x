// SPDX-License-Identifier: Apache-2.0

public extension HoldPromptContent {
    /// What VoiceOver says once, as the prompt comes: "Held. Claude Code tried to send 1.2 MB to an address Sight
    /// doesn't recognize. Stops by itself in 0:24."
    func announcement(countdown: ActivityCellText) -> String {
        [VitalsText.sentences([held.spoken]), sentence.spoken, VitalsText.sentences([countdown.spoken])]
            .joined(separator: " ")
    }
}

/// What VoiceOver reads for the hold prompt (views.md §12.13). The views attach these and compose nothing themselves,
/// so each is pinned word for word by `HoldPromptSpokenTests`, and `HoldPromptAccessibilityTests` finds each in the
/// tree the view gives. Every name is read from its plain reading.
enum HoldPromptSpoken {
    /// The strip, as one element: "Held", then the countdown.
    static func strip(_ prompt: HoldPromptContent, countdown: ActivityCellText) -> SpokenElement {
        SpokenElement(label: prompt.held.spoken, value: countdown.spoken)
    }

    /// Who, as one element: the name, then what it is, the project and the program.
    static func who(_ who: HoldPromptContent.Who) -> SpokenElement {
        let rest = [kind(who.actor), who.project?.spoken, who.tool?.spoken].compactMap(\.self)
        return SpokenElement(label: who.name.spoken, value: VitalsText.listing(rest))
    }

    /// The word of the chip beside a name: an agent's or a bot's.
    static func kind(_ actor: ActivityLine.Actor) -> String? {
        switch actor {
        case .agent: ConnectionsText.agent
        case .bot: ConnectionsText.bot
        case .system, .other: nil
        }
    }

    /// Where, as one element: its label, then the place, its service and what is known of it.
    static func place(_ place: HoldPromptContent.Place) -> SpokenElement {
        let parts = [place.name.text.spoken, place.service?.spoken, place.name.note?.spoken].compactMap(\.self)
        return SpokenElement(label: HoldPromptText.place, value: VitalsText.listing(parts))
    }

    /// Why, as one element: its label, then each reason.
    static func why(_ lines: [ActivityCellText]) -> SpokenElement {
        SpokenElement(label: HoldPromptText.why, value: VitalsText.listing(lines.map(\.spoken)))
    }

    /// An answer: its name, by which a person can also say it, then what it does. What it does is its value and no
    /// hint, since hints can be turned off.
    static func choice(_ choice: HoldPromptContent.Choice) -> SpokenElement {
        SpokenElement(label: choice.label.spoken, value: choice.consequence.spoken)
    }

    /// The answer in the step for the scope: its name, then exactly what it adds.
    static func confirm(_ step: HoldPromptContent.ScopeStep) -> SpokenElement {
        SpokenElement(label: step.confirm.spoken, value: step.sentence.spoken)
    }

    /// A lasting answer's further line in the details.
    static func detail(_ choice: HoldPromptContent.Choice, _ detail: ActivityCellText) -> SpokenElement {
        SpokenElement(label: choice.label.spoken, value: detail.spoken)
    }

    /// What decided it, as one element: its label, then the reason and each signal with its strength.
    static func decision(_ details: HoldPromptDetails) -> SpokenElement {
        let signals = details.signals.flatMap { [$0.text.spoken, $0.strength].compactMap(\.self) }
        let reason = [details.reason?.spoken].compactMap(\.self)
        return SpokenElement(label: HoldPromptText.decision, value: VitalsText.listing(reason + signals))
    }
}
