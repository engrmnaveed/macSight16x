// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The update window's headline. It is a heading, and asks for VoiceOver's focus as it appears: a check that ends takes
/// its button away, and nothing else would say what came of it.
struct UpdateHeadline: View {
    let text: String

    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        Text(verbatim: text)
            .sightType(.heading)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .readingFocus($isRead)
            .frameProbe("headline")
            .onAppear { isRead = true }
    }
}

/// How much of a download is here, in the meter's two inks. The line above it says the same in numbers, so it is hidden
/// from VoiceOver.
struct UpdateBar: View {
    /// From 0 to 1. Anything else is drawn as the nearest of the two.
    let share: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusXs, style: .continuous)
        ZStack(alignment: .leading) {
            shape.fill(SightColor.cellOff)
                .frame(width: UpdateLayout.contentWidth, height: UpdateLayout.bar)
                .frameProbe("bar")
            Rectangle().fill(SightColor.cellOn)
                .frame(width: UpdateLayout.contentWidth * min(max(share, 0), 1), height: UpdateLayout.bar)
                .frameProbe("bar.share")
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

/// What changed in the version that is offered: a heading, and a card with the lines. The text came over the network.
/// So nothing in it is read as markup, nothing of it is drawn outside the card, and past a height it scrolls. VoiceOver
/// has all of it as the value of one element with a name of the app's, never as sentences beside the app's own.
struct UpdateNotesCard: View {
    let heading: String
    let spokenName: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: UpdateLayout.notesTitleSpacing) {
            Text(verbatim: heading)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("notes.heading")
                .padding(.horizontal, UpdateLayout.notesTitleSpacing)
            ActivityHeightCap(maximum: UpdateLayout.notesMaximum) {
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView(.vertical) { list }
                }
            }
            // Marks stacked on one letter are drawn far outside its line, and would stand over Sight's own words.
            .clipShape(RoundedRectangle(cornerRadius: SightRadius.radiusLg, style: .continuous))
            .systemCard(fill: SightColor.surface0)
            .accessibilityElement(children: .ignore)
            // Without a kind of its own the element would have its value only as a description of one (`HoldElement`).
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(Text(verbatim: spokenName))
            .accessibilityValue(Text(verbatim: lines.joined(separator: "\n")))
            .frameProbe("notes.card")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: UpdateLayout.noteSpacing) {
            ForEach(lines.indices, id: \.self) { index in
                Text(verbatim: lines[index])
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("note.\(index)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UpdateLayout.notesInset)
    }
}
