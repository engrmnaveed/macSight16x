// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The place of one answer: as high as the most the answer can come to say needs, whatever it says now, and left empty
/// while the answer is not offered. So no answer under it moves, and none comes to stand where another was.
///
/// In an empty place there is no button, not one that is hidden, so nothing there can be pressed or reached.
struct HoldChoicePlace: View {
    let forms: HoldPromptForms.Answer
    /// The answer as it is now, or `nil` while it is not offered.
    let choice: HoldPromptContent.Choice?
    /// Whether the step for the scope stands in the answers' place, so that this one is left empty.
    let isUnderStep: Bool
    let press: (HoldPromptContent.Answer) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(everyConsequence.enumerated()), id: \.offset) { _, consequence in
                HoldChoiceWords(
                    label: choice?.label ?? forms.label, consequence: consequence,
                    lines: HoldLayout.lines(forms.answer)
                )
            }
        }
        .modifier(HoldChoiceBox())
        .hidden()
        .modifier(HoldKeptHeight())
        .overlay {
            if let choice, !isUnderStep {
                HoldChoiceButton(choice: choice) { press(choice.answer) }
            }
        }
        .frameProbe("room.\(forms.answer)")
    }

    /// What it says now is among them, so that it has its room also where whoever made the forms left it out.
    private var everyConsequence: [ActivityCellText] {
        forms.consequences + [choice?.consequence].compactMap(\.self)
    }
}

/// An answer to a hold (C1b: `.btn` at full width, two lines): its label over what it does. Keep stopped is ink-filled,
/// the others `surface-1` with a `line-strong` border. It fills the place it is given.
///
/// It is a button like any other, so Tab reaches it with keyboard navigation on, Space presses it, and VoiceOver reads
/// and presses it. It has no key of its own and asks for no focus.
private struct HoldChoiceButton: View {
    let choice: HoldPromptContent.Choice
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            HoldChoiceWords(
                label: choice.label, consequence: choice.consequence, lines: HoldLayout.lines(choice.answer),
                ink: isFilled ? SightColor.surface1 : SightColor.ink2
            )
            .frameProbe("choice.\(choice.answer).words")
        }
        .buttonStyle(HoldChoiceStyle(isFilled: isFilled))
        .spoken(HoldPromptSpoken.choice(choice))
        .frameProbe("choice.\(choice.answer)")
    }

    private var isFilled: Bool {
        choice.answer == .keepStopped
    }
}

/// An answer's label on one line, over what it does on `lines` at most.
private struct HoldChoiceWords: View {
    let label: ActivityCellText
    let consequence: ActivityCellText
    let lines: Int
    var ink = SightColor.ink2

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.text)
                .networkType(.body, weight: .semibold)
                .lineLimit(1)
            HoldWords(consequence, in: .caption)
                .sightType(.caption)
                .foregroundStyle(ink)
                .lineLimit(lines)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The box of an answer around its words: the panel's width, and 44 high or what the words need.
private struct HoldChoiceBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, HoldLayout.choiceSide)
            .padding(.vertical, HoldLayout.choicePadding)
            .frame(maxWidth: .infinity, minHeight: HoldLayout.choiceHeight, alignment: .topLeading)
    }
}

/// How an answer is drawn, and under the pointer: ink-filled on `ink-2`, the others on `surface-3`.
private struct HoldChoiceStyle: ButtonStyle {
    let isFilled: Bool

    func makeBody(configuration: Configuration) -> some View {
        HoldChoiceBody(isFilled: isFilled, configuration: configuration)
    }
}

private struct HoldChoiceBody: View {
    let isFilled: Bool
    let configuration: ButtonStyleConfiguration

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        configuration.label
            .foregroundStyle(isFilled ? SightColor.surface1 : SightColor.ink)
            .modifier(HoldChoiceBox())
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(border, lineWidth: HairlineDivider.width))
            .contentShape([.interaction, .focusEffect], shape)
            .onHover { isHovered = $0 }
    }

    private var isLit: Bool {
        isHovered || configuration.isPressed
    }

    private var fill: Color {
        if isFilled {
            return isLit ? SightColor.ink2 : SightColor.ink
        }
        return isLit ? SightColor.surface3 : SightColor.surface1
    }

    private var border: Color {
        isFilled ? fill : SightColor.lineStrong
    }
}

/// The place of "Add to scope…", left empty while the step it opens is there. As in an answer's place there is no
/// button then, and the place stays as wide as the link, so that the pause does not grow into it.
struct HoldLinkPlace: View {
    let label: ActivityCellText
    let isUnderStep: Bool
    let press: () -> Void

    var body: some View {
        Text(label.text)
            .modifier(HoldLinkWords())
            .hidden()
            .overlay {
                if !isUnderStep {
                    Button(action: press) {
                        Text(label.text)
                    }
                    .buttonStyle(HoldLinkStyle())
                    .accessibilityLabel(label.spoken)
                    .frameProbe("footer.link")
                }
            }
            .fixedSize()
            .frameProbe("footer.scope")
    }
}

/// The link's words (C1b: underlined, in `t-body`), at least `size-hit` high.
private struct HoldLinkWords: ViewModifier {
    func body(content: Content) -> some View {
        content
            .sightType(.body)
            .underline()
            .lineLimit(1)
            .frame(minHeight: SightSize.sizeHit)
    }
}

/// How the link is drawn (C1b: in `ink-2`), and in `ink` while it is pressed.
private struct HoldLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(HoldLinkWords())
            .foregroundStyle(configuration.isPressed ? SightColor.ink : SightColor.ink2)
            .contentShape(Rectangle())
    }
}
