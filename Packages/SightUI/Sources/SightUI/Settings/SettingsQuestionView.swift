// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// A question of Settings before something is done, with its two answers. No frame draws one.
///
/// Return and Escape are both the answer that changes nothing, and that button is the prominent one, so nobody says yes
/// by pressing a key at a question they have not read. The button that says yes is only ever pressed itself. Nothing is
/// begun here: each answer is told to the app, which owns what follows from it.
struct SettingsQuestionView: View {
    let question: SettingsQuestion
    let confirm: @MainActor () -> Void
    let cancel: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 0) {
            words
                .padding(SettingsLayout.sheetInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HairlineDivider()
            answers
        }
        .background(SightColor.surface1)
        .frameProbe("question")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.questionSpacing) {
            SettingsQuestionTitle(title: question.title)
            ForEach(question.lines.indices, id: \.self) { index in
                Text(verbatim: question.lines[index])
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("question.\(index)")
            }
        }
    }

    private var answers: some View {
        HStack(spacing: SightSpacing.space2) {
            Spacer(minLength: 0)
            Button(action: confirm) {
                if question.id == .deletingEverything {
                    DeletingLabel(title: question.confirm, probe: "question.confirm")
                } else {
                    Text(verbatim: question.confirm)
                        .frameProbe("question.confirm.label")
                }
            }
            .buttonStyle(.sightPlain)
            .frameProbe("question.confirm")
            SettingsCancelAnswer(label: question.cancel, cancel: cancel, startsFocused: true)
                .frameProbe("question.cancel")
        }
        .padding(SettingsLayout.sheetInset)
    }
}

/// In every question Return and Escape both cancel. No other answer gets a key.
struct SettingsCancelAnswer: View {
    let label: String
    let cancel: @MainActor () -> Void
    /// Whether the keyboard focus starts here. With Keyboard navigation on, the first button would take it, and Space
    /// would say yes.
    var startsFocused = false

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(label, action: cancel)
            .buttonStyle(.sightProminent)
            .keyboardShortcut(.cancelAction)
            .focused($isFocused)
            .background { returnKey }
            .task {
                guard startsFocused else { return }
                try? await Task.sleep(for: .milliseconds(100))
                isFocused = true
            }
    }

    /// A button has one key, so Return has a button of its own, which nobody sees, hears of or can reach otherwise.
    private var returnKey: some View {
        Button(label, action: cancel)
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .focusable(false)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What is asked. It is a heading, and asks for VoiceOver's focus as it appears: where the question takes the place of
/// a list, nothing else would say that there is one.
struct SettingsQuestionTitle: View {
    let title: ActivityCellText

    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        Text(title.text)
            .sightType(.heading)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(title.spoken)
            .accessibilityAddTraits(.isHeader)
            .readingFocus($isRead)
            .frameProbe("question.title")
            .onAppear { isRead = true }
    }
}
