// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The hold prompt (C1, "sentence first"; docs/engineering/views.md §12.13): the strip with the one countdown, who,
/// what was tried, where, why, the answers with what each does, the footer, and the details under it.
///
/// It never takes the keyboard by itself: it asks for no focus, has no default button and no key of its own, so typing
/// answers nothing. Every control is a button, so a person who brings the keyboard to the panel reaches each with Tab
/// and presses it with Space, and VoiceOver reads and presses each.
///
/// Nothing the program that is held can do moves an answer. The sentence and each answer have the room of all they can
/// come to say (`HoldPromptForms`), an answer that is not offered now leaves its place empty, whatever else comes and
/// goes stands under the answers, and the details open under the footer. Nothing animates.
public struct HoldPromptView: View {
    private let prompt: HoldPromptContent
    private let state: HoldPromptState
    private let actions: HoldPromptActions
    private let showsDetails: Bool

    /// Draws a prompt.
    public init(_ prompt: HoldPromptContent, state: HoldPromptState, actions: HoldPromptActions) {
        self.init(prompt, state: state, actions: actions, showsDetails: false)
    }

    /// Draws a prompt with its details open from the start, for previews and the frame checks.
    init(_ prompt: HoldPromptContent, state: HoldPromptState, actions: HoldPromptActions, showsDetails: Bool) {
        self.prompt = prompt
        self.state = state
        self.actions = actions
        self.showsDetails = showsDetails
    }

    public var body: some View {
        // A new hold is a new view: a press begun on the last one ends in nothing, and its details are closed.
        HoldPromptBody(prompt: prompt, state: state, actions: actions, isShowingDetails: showsDetails)
            .id(prompt.id)
    }
}

private struct HoldPromptBody: View {
    let prompt: HoldPromptContent
    let state: HoldPromptState
    let actions: HoldPromptActions
    @State var isShowingDetails: Bool

    /// The step for the scope, while it stands in place of the answers.
    private var step: HoldPromptContent.ScopeStep? {
        state.isAddingToScope ? prompt.scopeStep : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HoldStrip(prompt: prompt, countdown: state.countdown)
            about
            answers
            HoldNotes(said: state.lines, facts: [prompt.limit].compactMap(\.self) + prompt.waiting)
                .modifier(HoldKeptHeight())
                .padding(.horizontal, HoldLayout.side)
                .padding(.bottom, HoldLayout.choicesBottom)
            footer
            if isShowingDetails {
                HoldDetails(prompt: prompt)
            }
        }
        .modifier(HoldChrome())
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: HoldLayout.aboutGap) {
            HoldWho(who: prompt.who)
            sentence
            VStack(alignment: .leading, spacing: HoldLayout.factGap) {
                place
                if !prompt.why.isEmpty {
                    why
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(HoldKeptHeight())
        .padding(HoldLayout.aboutInsets)
        .frameProbe("about")
    }

    /// The sentence, in the room of the longest it can come to be.
    private var sentence: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(prompt.forms.sentences.enumerated()), id: \.offset) { _, form in
                HoldSentence(text: form)
                    .hidden()
            }
            HoldSentence(text: prompt.sentence)
                .accessibilityLabel(prompt.sentence.spoken)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("sentence")
        }
        .frameProbe("room.sentence")
    }

    private var place: some View {
        HoldFact(label: HoldPromptText.place, probe: "place") {
            Text(prompt.place.name.text.text)
                .sightType(ActivityStyle.cell(prompt.place.name.style))
                .foregroundStyle(prompt.place.name.isKnown ? SightColor.ink : SightColor.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("place.name")
            if let service = prompt.place.service {
                HoldLine(text: service, ink: SightColor.ink)
                    .frameProbe("place.service")
            }
            if let caption = prompt.place.name.note {
                HoldLine(text: caption)
                    .frameProbe("place.caption")
            }
        }
        .spoken(HoldPromptSpoken.place(prompt.place))
    }

    private var why: some View {
        HoldFact(label: HoldPromptText.why, probe: "why") {
            ForEach(Array(prompt.why.enumerated()), id: \.offset) { place, line in
                HoldLine(text: line)
                    .frameProbe("why.\(place)")
            }
        }
        .spoken(HoldPromptSpoken.why(prompt.why))
    }

    /// The answers, or the step for the scope in their place. The step keeps the answers' room, so that the footer
    /// stays where it is.
    private var answers: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: HoldLayout.choiceGap) {
                ForEach(prompt.forms.places(for: prompt.choices), id: \.answer) { forms in
                    HoldChoicePlace(forms: forms, choice: prompt.choices.first { $0.answer == forms.answer }) {
                        actions.answer($0, prompt.id)
                    }
                }
            }
            .modifier(HoldAway(isAway: step != nil))
            if let step {
                scope(step)
            }
        }
        .padding(.horizontal, HoldLayout.side)
        .frameProbe("answers")
    }

    private func scope(_ step: HoldPromptContent.ScopeStep) -> some View {
        VStack(alignment: .leading, spacing: HoldLayout.aboutGap) {
            Text(step.sentence.text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(step.sentence.spoken)
                .frameProbe("step.sentence")
            HStack(spacing: HoldLayout.choiceGap) {
                Button {
                    actions.answer(.addToScope, prompt.id)
                } label: {
                    Text(step.confirm.text)
                }
                .buttonStyle(.sightPlain)
                .spoken(HoldPromptSpoken.confirm(step))
                .frameProbe("step.confirm")
                Button {
                    actions.setAddingToScope(false, prompt.id)
                } label: {
                    Text(step.back.text)
                }
                .buttonStyle(.sightQuiet)
                .accessibilityLabel(step.back.spoken)
                .frameProbe("step.back")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: HoldLayout.footerGap) {
            if let opens = prompt.scopeStep?.opens {
                Button {
                    actions.setAddingToScope(true, prompt.id)
                } label: {
                    Text(opens.text)
                }
                .buttonStyle(HoldLinkStyle())
                .accessibilityLabel(opens.spoken)
                .fixedSize()
                .modifier(HoldAway(isAway: step != nil))
                .frameProbe("footer.scope")
            }
            Spacer(minLength: 0)
            if let pause = prompt.pause {
                // The one name on the prompt that is cut, at its end: it is whole above.
                Button {
                    actions.pause(prompt.id)
                } label: {
                    Text(pause.text)
                }
                .buttonStyle(.sightQuiet)
                .accessibilityLabel(pause.spoken)
                .frameProbe("footer.pause")
            }
            let details = isShowingDetails ? prompt.details.hide : prompt.details.show
            Button {
                isShowingDetails.toggle()
            } label: {
                Text(details.text)
            }
            .buttonStyle(.sightQuiet)
            .accessibilityLabel(details.spoken)
            .fixedSize()
            .frameProbe("footer.details")
        }
        .padding(.leading, HoldLayout.side)
        .padding(.trailing, HoldLayout.footerTrailing)
        .frame(height: SightSize.sizeRow2)
        .background(SightColor.surface0)
        .overlay(alignment: .top) { HairlineDivider() }
        .frameProbe("footer")
    }
}

/// What stands under the answers: what the panel says of an earlier answer or of a prompt that keeps changing, then why
/// an answer is missing, and what waits besides the sentence's connection. No frame draws them; they are here so that
/// one that comes or goes moves no answer.
private struct HoldNotes: View {
    let said: [ActivityCellText]
    let facts: [ActivityCellText]

    var body: some View {
        VStack(alignment: .leading, spacing: HoldLayout.factGap) {
            ForEach(Array(said.enumerated()), id: \.offset) { place, line in
                Text(line.text)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(line.spoken)
                    .frameProbe("notes.said.\(place)")
            }
            if !facts.isEmpty {
                VStack(alignment: .leading, spacing: HoldLayout.lineGap) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { place, line in
                        HoldLine(text: line)
                            .accessibilityLabel(line.spoken)
                            .frameProbe("notes.\(place)")
                    }
                }
            }
        }
        .padding(.top, said.isEmpty && facts.isEmpty ? 0 : HoldLayout.notesTop)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
