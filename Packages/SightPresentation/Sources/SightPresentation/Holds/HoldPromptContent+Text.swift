// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy
import SightUI

extension HoldPromptContent {
    /// What the hold prompt draws (C1; docs/engineering/views.md §12.13), from what `SightExplain` says of the hold.
    ///
    /// Every word is the text's. Decided here is only the type each is set in, from which part it is and what the place
    /// is, never from what it says.
    init(_ text: HoldText) {
        self.init(
            id: text.hold,
            held: ActivityCellText(text.held),
            who: Who(text.who),
            sentence: ActivityCellText(text.sentence, style: .title),
            place: Place(text.place),
            why: text.why.map { ActivityCellText($0.sentence, style: .caption) },
            choices: text.choices.map(Choice.init),
            forms: HoldPromptForms(text.forms),
            scopeStep: text.scopeStep.map(ScopeStep.init),
            limit: text.limit.map { ActivityCellText($0, style: .caption) },
            waiting: text.waiting.map { ActivityCellText($0, style: .caption) },
            pause: text.pause.map { ActivityCellText($0) },
            details: HoldPromptDetails(text.details)
        )
    }
}

extension HoldPromptContent.Answer {
    /// The answer a choice is drawn as.
    init(_ choice: HoldChoice) {
        self = switch choice {
        case .keepStopped: .keepStopped
        case .allowOnce: .allowOnce
        case .allowForSession: .allowForSession
        case .addToScope: .addToScope
        }
    }

    /// The choice a click on it makes.
    var choice: HoldChoice {
        switch self {
        case .keepStopped: .keepStopped
        case .allowOnce: .allowOnce
        case .allowForSession: .allowForSession
        case .addToScope: .addToScope
        }
    }
}

extension HoldPromptContent.Who {
    /// The Who row.
    init(_ who: HoldText.Who) {
        self.init(
            ActivityLine.Actor(who.kind),
            name: ActivityCellText(who.name),
            project: who.project.map { ActivityCellText($0, style: .caption) },
            tool: who.tool.map { ActivityCellText($0, style: .caption) }
        )
    }
}

extension HoldPromptContent.Place {
    /// The Where row. A host and an address take the type for data, and words that stand in their place take words'.
    init(_ place: HoldText.Place) {
        let style: ActivityCellText.Style = switch place.kind {
        case .host, .address: .dataSmall
        case .thisMac, .notKnown: .body
        }
        self.init(
            InspectedFact.Line(
                ActivityCellText(place.name, style: style),
                style: style,
                note: place.caption.map { ActivityCellText($0, style: .caption) },
                isKnown: place.kind != .notKnown
            ),
            service: place.service.map { ActivityCellText($0, style: .caption) }
        )
    }
}

extension HoldPromptContent.Choice {
    /// One of the answers drawn at full width.
    init(_ choice: HoldText.Choice) {
        self.init(
            HoldPromptContent.Answer(choice.choice),
            label: ActivityCellText(choice.label),
            consequence: ActivityCellText(choice.consequence, style: .caption),
            detail: choice.detail.map { ActivityCellText($0, style: .caption) }
        )
    }
}

extension HoldPromptContent.ScopeStep {
    /// The step for the scope. What it names goes back with the answer, and not through the view
    /// (`HoldText.ScopeStep.target`).
    init(_ step: HoldText.ScopeStep) {
        self.init(
            opens: ActivityCellText(step.opens),
            sentence: ActivityCellText(step.sentence),
            confirm: ActivityCellText(step.confirm),
            back: ActivityCellText(step.back)
        )
    }
}

extension HoldPromptForms {
    /// Everything that can come to stand in the prompt's places.
    init(_ forms: HoldText.Forms) {
        self.init(
            sentences: forms.sentences.map { ActivityCellText($0, style: .title) },
            answers: forms.answers.map { form in
                Answer(
                    HoldPromptContent.Answer(form.choice),
                    label: ActivityCellText(form.label),
                    consequences: form.consequences.map { ActivityCellText($0, style: .caption) }
                )
            }
        )
    }
}

extension HoldPromptDetails {
    /// What "Show details" opens.
    init(_ details: HoldText.Details) {
        self.init(
            show: ActivityCellText(HoldText.detailsLabel(open: false)),
            hide: ActivityCellText(HoldText.detailsLabel(open: true)),
            facts: [details.host, details.address].compactMap(\.self).map(InspectedFact.init(inPrompt:)),
            ports: details.ports.map { ActivityCellText($0, style: .caption) },
            reason: details.reason.map { ActivityCellText($0, style: .caption) },
            signals: details.signals.map {
                Signal(ActivityCellText($0.sentence, style: .caption), strength: $0.strengthWord)
            }
        )
    }
}

private extension InspectedFact {
    /// A fact of the prompt's details, in their smaller type, with no "?": words that stand where one is missing take
    /// the type of the words around them.
    init(inPrompt field: InspectorField) {
        self.init(
            Kind(field.id),
            label: field.label,
            lines: field.lines.map { line in
                let style: ActivityCellText.Style = line.isKnown ? .dataSmall : .caption
                return Line(
                    ActivityCellText(line.text, style: style),
                    style: style,
                    note: line.note.map { ActivityCellText($0, style: .caption) },
                    isKnown: line.isKnown
                )
            }
        )
    }
}
