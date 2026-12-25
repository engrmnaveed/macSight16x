// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What the tab for privacy and data asks of the app.
public struct PrivacyAndDataActions {
    /// Deleting everything.
    public struct Deleting {
        var ask: @MainActor () -> Void
        var confirm: @MainActor () -> Void
        var cancel: @MainActor () -> Void

        /// Makes the actions: the row's button, which asks, and the two answers. The sheet also cancels when it goes
        /// without an answer, and after one, when there is nothing left to cancel.
        public init(
            ask: @escaping @MainActor () -> Void,
            confirm: @escaping @MainActor () -> Void,
            cancel: @escaping @MainActor () -> Void
        ) {
            self.ask = ask
            self.confirm = confirm
            self.cancel = cancel
        }
    }

    var deleting: Deleting
    var browsers: BrowserListActions

    /// Makes the actions, with those of the sheet with the list of browsers. Opening that sheet asks nothing.
    public init(deleting: Deleting, browsers: BrowserListActions) {
        self.deleting = deleting
        self.browsers = browsers
    }
}

/// The tab of Settings for privacy and data (E5): how long each thing is kept, deleting what was recorded, the apps
/// treated as browsers, and what leaves this Mac.
///
/// It is as high as what is in it until a limit, and past that it scrolls, its last line with the rest, as a pane of
/// System Settings does.
public struct PrivacyAndDataView: View {
    private let page: PrivacyAndDataPage
    private let question: SettingsQuestion?
    private let browsers: BrowserListPage
    private let heightLimit: CGFloat
    private let actions: PrivacyAndDataActions

    @State private var showsBrowsers = false

    /// Makes the tab.
    ///
    /// - Parameters:
    ///   - page: What it shows.
    ///   - question: The question before everything is deleted, while it is asked. It stands in a sheet over the tab.
    ///   - browsers: What the other sheet shows, which the browsers' row opens.
    ///   - heightLimit: The most height it takes: `SettingsLayout.tallestTab`, or less on a display with less room.
    ///   - actions: What it asks of the app.
    public init(
        _ page: PrivacyAndDataPage,
        question: SettingsQuestion?,
        browsers: BrowserListPage,
        heightLimit: CGFloat = SettingsLayout.tallestTab,
        actions: PrivacyAndDataActions
    ) {
        self.page = page
        self.question = question
        self.browsers = browsers
        self.heightLimit = heightLimit
        self.actions = actions
    }

    public var body: some View {
        SettingsPage(heightLimit: heightLimit) {
            keeping
            SettingsSection(title: page.yourData.title, probe: "data") {
                SettingsActRow(act: page.yourData, deletes: true, probe: "delete", press: actions.deleting.ask)
            }
            SettingsSection(title: page.browsers.title, probe: "browsers") {
                SettingsActRow(act: page.browsers, probe: "list") { showsBrowsers = true }
            }
            .sheet(isPresented: $showsBrowsers, onDismiss: actions.browsers.closed) {
                BrowserListView(page: browsers, actions: actions.browsers) { showsBrowsers = false }
            }
            requests
            SettingsNote(text: page.footer, probe: "footer")
        }
        .sheet(item: asked) { question in
            SettingsQuestionView(
                question: question, confirm: actions.deleting.confirm, cancel: actions.deleting.cancel
            )
            .frame(width: SettingsLayout.questionWidth)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The question as the app has it. A sheet that goes for any other reason than an answer is a no. Not private, so
    /// that a test can let the sheet go.
    var asked: Binding<SettingsQuestion?> {
        Binding(
            get: { question },
            set: { question in
                if question == nil {
                    actions.deleting.cancel()
                }
            }
        )
    }

    private var keeping: some View {
        SettingsSection(title: page.keeping.title, note: page.keeping.note, probe: "keeping") {
            facts(page.keeping.times, probe: "keeping")
        }
    }

    private var requests: some View {
        SettingsSection(title: page.requests.title, probe: "leaves") {
            facts(page.requests.items, probe: "leaves")
            SettingsEndingRow(ending: page.requests.ending, note: page.requests.note, probe: "leaves.ending")
                .overlay(alignment: .top) {
                    if !page.requests.items.isEmpty {
                        HairlineDivider()
                    }
                }
        }
    }

    private func facts(_ facts: [PrivacyAndDataPage.Fact], probe: String) -> some View {
        ForEach(facts.indices, id: \.self) { index in
            SettingsRow(title: facts[index].title, caption: facts[index].text, probe: "\(probe).\(index)") {}
                .overlay(alignment: .top) {
                    if index > 0 {
                        HairlineDivider()
                    }
                }
        }
    }
}

/// A row that says what it is for and how it stands, with the button that does it. The Tab key leads to the button
/// alone, so that says both as well.
private struct SettingsActRow: View {
    let act: PrivacyAndDataPage.Act
    /// Whether what it does is to delete, which the button's glyph and color say too (E5).
    var deletes = false
    let probe: String
    let press: @MainActor () -> Void

    var body: some View {
        SettingsRow(title: act.name, caption: act.caption, status: act.status, probe: probe) {
            Button(action: press) {
                if deletes {
                    DeletingLabel(title: act.button, probe: probe)
                } else {
                    Text(verbatim: act.button)
                        .frameProbe(probe + ".label")
                }
            }
            .buttonStyle(.sightPlain)
            .fixedSize()
            .disabled(!act.isEnabled)
            .opacity(act.isEnabled ? 1 : WindowLayout.disabledSegmentOpacity)
            .accessibilityHint([act.status, act.caption].compactMap(\.self).joined(separator: " "))
            .frameProbe(probe + ".button")
        }
    }
}

/// The label of a button that deletes: an octagon and the words, both in `danger` (E5: `.g.stop`).
struct DeletingLabel: View {
    let title: String
    /// What the frame checks call the button.
    let probe: String

    var body: some View {
        HStack(spacing: SightSpacing.space1) {
            Image(systemName: ActivityLead.symbol(.stopped))
                .accessibilityHidden(true)
                .frameProbe(probe + ".glyph")
            Text(verbatim: title)
                .frameProbe(probe + ".label")
        }
        .foregroundStyle(SightColor.danger)
    }
}

/// The row that closes a list: that there is nothing else, and a line under it if it has one (E5: `.t-strong`).
private struct SettingsEndingRow: View {
    let ending: String
    let note: String?
    let probe: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: ending)
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .frameProbe(probe + ".name")
            if let note {
                Text(verbatim: note)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink2)
                    .frameProbe(probe + ".note")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(ending)
        .accessibilityValue(note ?? "")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SettingsLayout.rowInsets)
        .frame(minHeight: SettingsLayout.rowHeight)
        .frameProbe(probe)
    }
}
