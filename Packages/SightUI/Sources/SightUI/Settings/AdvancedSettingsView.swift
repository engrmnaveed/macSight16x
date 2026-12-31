// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The page of Advanced (E6) and the sheet over it. The app owns the question and everything that follows.
public struct AdvancedSettingsView<Action: Sendable & Hashable>: View {
    private let row: UninstallRow
    private let sheet: UninstallPage<Action>?
    private let ask: @MainActor () -> Void
    private let press: @MainActor (Action) -> Void

    /// The sheet stays up for the question, a cancellable wait or a notice while Sight is still running.
    public init(
        _ row: UninstallRow, sheet: UninstallPage<Action>?,
        ask: @escaping @MainActor () -> Void, press: @escaping @MainActor (Action) -> Void
    ) {
        self.row = row
        self.sheet = sheet
        self.ask = ask
        self.press = press
    }

    public var body: some View {
        SettingsPage {
            SettingsSection(title: row.heading, probe: "uninstall") {
                SettingsRow(title: row.title, caption: row.caption, probe: "uninstall.row") {
                    Button(row.button, action: ask)
                        .buttonStyle(.sightPlain)
                        .fixedSize()
                        .accessibilityHint(row.caption)
                        .frameProbe("uninstall.ask")
                }
            }
        }
        .sheet(isPresented: presented) {
            if let sheet {
                UninstallContentView(sheet, press: press)
            }
        }
    }

    /// Letting the sheet go without a press cancels only the step that put it up.
    var presented: Binding<Bool> {
        Binding(
            get: { sheet?.dismiss != nil },
            set: { shown in
                if !shown, let dismiss = sheet?.dismiss {
                    press(dismiss)
                }
            }
        )
    }
}

/// Both the sheet and the content of the last window. No words are looked up as it is drawn.
public struct UninstallContentView<Action: Sendable & Hashable>: View {
    private let page: UninstallPage<Action>
    private let press: @MainActor (Action) -> Void

    /// Takes the page prepared for this outcome, with what its buttons do.
    public init(_ page: UninstallPage<Action>, press: @escaping @MainActor (Action) -> Void) {
        self.page = page
        self.press = press
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let title = page.title {
                ViewThatFits(in: .vertical) {
                    bodyText(title)
                    ScrollsPastLimit(limit: .room) { bodyText(title) }
                }
                .id(title)
                HairlineDivider()
            }
            buttons
                .padding(SettingsLayout.sheetInset)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("uninstall.buttons")
        }
        .frame(width: SettingsLayout.questionWidth)
        .background(SightColor.surface1)
        .frameProbe("uninstall")
    }

    private func bodyText(_ title: String) -> some View {
        words(title)
            .frameProbe("uninstall.words")
            .padding(SettingsLayout.sheetInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: SettingsLayout.questionSpacing) {
            SettingsQuestionTitle(title: ActivityCellText(text: title, names: [], spoken: title, style: .heading))
            ForEach(page.lines.indices, id: \.self) { index in
                Text(verbatim: page.lines[index])
                    .sightType(.body)
                    .foregroundStyle(SightColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !page.paths.isEmpty {
                VStack(alignment: .leading, spacing: SightSpacing.space1) {
                    ForEach(page.paths.indices, id: \.self) { index in
                        Text(verbatim: page.paths[index])
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frameProbe("uninstall.path.\(index)")
                    }
                }
            }
            if let caption = page.caption {
                note(caption)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var buttons: some View {
        if page.buttons.contains(where: { $0.consequence != nil }) {
            VStack(alignment: .leading, spacing: SightSpacing.space4) {
                ForEach(page.buttons, id: \.action) { choice in
                    VStack(alignment: .leading, spacing: SightSpacing.space1) {
                        button(choice)
                            .accessibilityHint(choice.consequence ?? "")
                        if let consequence = choice.consequence {
                            note(consequence)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: SightSpacing.space2) {
                Spacer(minLength: 0)
                ForEach(page.buttons, id: \.action) { item in
                    button(item)
                }
            }
        }
    }

    private func button(_ item: UninstallPage<Action>.Button) -> some View {
        let act = { @MainActor in press(item.action) }
        return Group {
            switch item.style {
            case .delete:
                Button(action: act) { DeletingLabel(title: item.label, probe: "uninstall.delete") }
                    .buttonStyle(.sightPlain)
            case .plain:
                Button(item.label, action: act)
                    .buttonStyle(.sightPlain)
            case .cancel:
                SettingsCancelAnswer(label: item.label, cancel: act)
            case .prominent:
                Button(item.label, action: act)
                    .buttonStyle(.sightProminent)
            }
        }
        .disabled(!item.enabled)
        .opacity(item.enabled ? 1 : WindowLayout.disabledSegmentOpacity)
    }
}
