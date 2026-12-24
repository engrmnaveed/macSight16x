// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The content of the first run's window (D1, D2 and D6, and one screen of 1.0's own): one title, what goes with it,
/// and a footer with the steps and the buttons.
///
/// It draws the whole window, under its title bar too. Return presses the button that goes on. The choices of the last
/// screen are the window's to give, since Settings has the same two and each has one row (views.md §18).
public struct FirstRunView<Choices: View>: View {
    private let page: FirstRunPage
    private let vitals: GlanceVitalsModel?
    private let actions: FirstRunActions
    private let choices: Choices

    /// Makes a screen, with the vitals as they are now, or `nil` before the first reading.
    public init(
        _ page: FirstRunPage,
        vitals: GlanceVitalsModel?,
        actions: FirstRunActions,
        @ViewBuilder choices: () -> Choices
    ) {
        self.page = page
        self.vitals = vitals
        self.actions = actions
        self.choices = choices()
    }

    public var body: some View {
        VStack(spacing: 0) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, FirstRunLayout.side)
                // Another screen is another view, so its title appears, and asks to be read.
                .id(page.kind)
            FirstRunFooter(page: page, actions: actions)
        }
        .frame(width: FirstRunLayout.size.width, height: FirstRunLayout.size.height)
        .background(SightColor.surface1)
        .frameProbe("window")
    }

    @ViewBuilder private var screen: some View {
        switch page.kind {
        case .welcome: welcome
        case .vitals: vitalsBesideWords
        case .connections: connections
        case .menuBar: menuBar
        }
    }

    /// D1.
    private var welcome: some View {
        VStack(alignment: .leading, spacing: FirstRunLayout.partSpacing) {
            FirstRunMark()
            FirstRunHead(page: page, titleWidth: FirstRunLayout.welcomeTitleWidth)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: SightSpacing.space1) {
                ForEach(page.notes.indices, id: \.self) { index in
                    Text(verbatim: page.notes[index])
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("note.\(index)")
                }
            }
        }
        .padding(.top, FirstRunLayout.welcomeTop)
        .padding(.bottom, FirstRunLayout.notesBottom)
    }

    /// D2.
    private var vitalsBesideWords: some View {
        HStack(spacing: FirstRunLayout.vitalsSpacing) {
            FirstRunHead(page: page)
                .frame(maxWidth: .infinity, alignment: .leading)
            FirstRunVitals(vitals: vitals)
        }
        .frame(maxHeight: .infinity)
        .padding(.top, FirstRunLayout.vitalsTop)
    }

    /// The screen with no frame.
    private var connections: some View {
        VStack(alignment: .leading, spacing: FirstRunLayout.partSpacing) {
            FirstRunHead(page: page)
            if let list = page.list {
                FirstRunList(list: list)
            }
        }
        .padding(.top, FirstRunLayout.top)
    }

    /// D6.
    private var menuBar: some View {
        VStack(alignment: .leading, spacing: FirstRunLayout.partSpacing) {
            FirstRunHead(page: page)
            if let rows = page.meterRows {
                FirstRunMeter(meter: vitals?.meter, rows: rows)
            }
            if let line = page.insteadOfChoices {
                Text(verbatim: line)
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frameProbe("insteadOfChoices")
            } else {
                choices
                    .frameProbe("choices")
            }
        }
        .padding(.top, FirstRunLayout.top)
    }
}

/// The footer: the steps, a notice if there is one, "Back" where there is a screen to go back to, and the button that
/// goes on (`.onb > footer`).
private struct FirstRunFooter: View {
    let page: FirstRunPage
    let actions: FirstRunActions

    var body: some View {
        HStack(spacing: SightSpacing.space2) {
            FirstRunSteps(step: page.step)
            if let notice = page.notice {
                Text(verbatim: notice)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe("notice")
                    .padding(.leading, SightSpacing.space2)
            }
            Spacer(minLength: 0)
            if let back = page.buttons.back {
                Button(back, action: actions.back)
                    .buttonStyle(.sightQuiet)
                    .frameProbe("back")
            }
            Button(page.buttons.forward, action: actions.forward)
                .buttonStyle(.sightProminent)
                .keyboardShortcut(.defaultAction)
                .frameProbe("forward")
        }
        .lineLimit(1)
        .padding(.leading, FirstRunLayout.side)
        .padding(.trailing, FirstRunLayout.footerTrailing)
        .frame(height: FirstRunLayout.footerHeight)
        .background(SightColor.surface0)
        .overlay(alignment: .top) { HairlineDivider() }
        .frameProbe("footer")
    }
}
