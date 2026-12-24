// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The content of the update window (M6-02, docs/engineering/views.md §19.5): a headline with a line under it, what
/// changed in the version that is offered, the bar of a download, and a footer with the buttons.
///
/// It draws nothing of the system's and nothing that moves by itself: while something is under way whose length is not
/// known, the headline says what, and no bar pretends to know. Return presses the main button once that is armed, and
/// Escape the one that ends it.
public struct UpdateWindowView<Action: Sendable & Hashable>: View {
    private let page: UpdatePage<Action>
    private let press: @MainActor (Action) -> Void

    /// Makes the content, with what a press of any button does.
    public init(_ page: UpdatePage<Action>, press: @escaping @MainActor (Action) -> Void) {
        self.page = page
        self.press = press
    }

    public var body: some View {
        VStack(spacing: 0) {
            words
                .frame(width: UpdateLayout.contentWidth, alignment: .leading)
                .frame(minHeight: UpdateLayout.leastWords, alignment: .top)
                .padding(UpdateLayout.side)
                // Another headline is another view, so it appears, and asks to be read.
                .id(page.headline)
            footer
        }
        .frame(width: UpdateLayout.width)
        .background(SightColor.surface1)
        .frameProbe("window")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            UpdateHeadline(text: page.headline)
            if let detail = page.detail {
                Text(verbatim: detail)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("detail")
                    .padding(.top, UpdateLayout.lineSpacing)
            } else if page.share != nil {
                // The line's room, so the bar doesn't move when the first amount comes.
                Color.clear
                    .frame(height: TypeStyle.body.lineHeight)
                    .padding(.top, UpdateLayout.lineSpacing)
            }
            if let share = page.share {
                UpdateBar(share: share)
                    .padding(.top, UpdateLayout.barSpacing)
            }
            if let notes = page.notes {
                UpdateNotesCard(heading: notes.heading, spokenName: notes.spokenName, lines: notes.lines)
                    .padding(.top, UpdateLayout.partSpacing)
            }
            if let explanation = page.explanation {
                Text(verbatim: explanation)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("explanation")
                    .padding(.top, UpdateLayout.partSpacing)
            }
        }
    }

    /// The buttons, the main one last, where a window's main button is. Its room stays while there is none, so nothing
    /// moves.
    private var footer: some View {
        HStack(spacing: SightSpacing.space2) {
            ForEach(page.buttons.others, id: \.self) { button in
                Button(button.title) { press(button.action) }
                    .buttonStyle(.sightPlain)
                    .frameProbe("other")
            }
            Spacer(minLength: 0)
            if let closing = page.buttons.closing {
                Button(closing.title) { press(closing.action) }
                    .buttonStyle(.sightPlain)
                    .keyboardShortcut(.cancelAction)
                    .frameProbe("closing")
            }
            if let main = page.buttons.main {
                Button(main.title) { press(main.action) }
                    .buttonStyle(.sightProminent)
                    .keyboardShortcut(page.buttons.isMainArmed ? KeyboardShortcut.defaultAction : nil)
                    .frameProbe("main")
            }
        }
        .padding(.horizontal, UpdateLayout.side)
        .frame(height: UpdateLayout.footerHeight)
        .background(SightColor.surface0)
        .overlay(alignment: .top) { HairlineDivider() }
        .frameProbe("footer")
    }
}
