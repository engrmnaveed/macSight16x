// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What the sheet with the apps treated as browsers asks of the app.
public struct BrowserListActions {
    var add: @MainActor () -> Void
    var remove: @MainActor (BrowserListPage.Row.ID) -> Void
    var confirm: @MainActor () -> Void
    var cancel: @MainActor () -> Void
    var closed: @MainActor () -> Void
    var opened: @MainActor () -> Void

    /// Makes the actions: the button that lets the person choose an app, the one in a row that asks whether to take
    /// the app off, the two answers to a question, and that the sheet is gone.
    public init(
        add: @escaping @MainActor () -> Void,
        remove: @escaping @MainActor (BrowserListPage.Row.ID) -> Void,
        confirm: @escaping @MainActor () -> Void,
        cancel: @escaping @MainActor () -> Void,
        closed: @escaping @MainActor () -> Void,
        opened: @escaping @MainActor () -> Void = {}
    ) {
        self.add = add
        self.remove = remove
        self.confirm = confirm
        self.cancel = cancel
        self.closed = closed
        self.opened = opened
    }
}

/// The sheet with the apps treated as browsers: each app with why it is there, a button that adds one, and in the rows
/// that have it a button that takes the app off. No frame draws it.
///
/// A question takes the list's place inside the sheet, which keeps its size, so no sheet stands on a sheet. Escape
/// closes the list, and at a question it goes back to it.
struct BrowserListView: View {
    let page: BrowserListPage
    /// Whether all of the list is drawn, however long it is, as an image needs it.
    var isWhole = false
    let actions: BrowserListActions
    let done: @MainActor () -> Void

    var body: some View {
        Group {
            if let question = page.question {
                SettingsQuestionView(question: question, confirm: actions.confirm, cancel: actions.cancel)
            } else {
                list
            }
        }
        .frame(width: SettingsLayout.noticesSize.width, height: isWhole ? nil : SettingsLayout.noticesSize.height)
        .background(SightColor.surface1)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrowserListHeading(page: page)
            HairlineDivider()
            ScrollsPastLimit(limit: isWhole ? .whole : .room) {
                rows
                    .frame(width: SettingsLayout.noticesSize.width)
                    // As a tab's page: a scroll bar that always shows stands in the rows' margin and moves nothing.
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frameProbe("browsers.room")
            }
            .scrollIndicatorsFlash(onAppear: true)
            .frame(maxHeight: .infinity, alignment: .top)
            HairlineDivider()
            footer
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(page.rows) { row in
                BrowserListRow(row: row, remove: page.buttons.remove, canChange: page.canChange) {
                    actions.remove(row.id)
                }
                .overlay(alignment: .top) {
                    if row.id != page.rows.first?.id {
                        HairlineDivider()
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            Button(page.buttons.add, action: actions.add)
                .buttonStyle(.sightPlain)
                .fixedSize()
                .disabled(!page.canChange)
                .opacity(page.canChange ? 1 : WindowLayout.disabledSegmentOpacity)
                .frameProbe("browsers.add")
            BrowserListLine(line: page.line)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(page.buttons.done, action: done)
                .buttonStyle(.sightPlain)
                .fixedSize()
                .keyboardShortcut(.cancelAction)
                .frameProbe("browsers.done")
        }
        .padding(SettingsLayout.sheetInset)
    }
}

/// The sheet's title and what being on the list means. The title asks for VoiceOver's focus as it appears, also when
/// the list comes back after a question, unless there is a refusal to hear.
private struct BrowserListHeading: View {
    let page: BrowserListPage

    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.titleSpacing) {
            Text(verbatim: page.title)
                .sightType(.heading)
                .foregroundStyle(SightColor.ink)
                .accessibilityAddTraits(.isHeader)
                .readingFocus($isRead)
                .frameProbe("browsers.heading")
            Text(verbatim: page.caption)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("browsers.caption")
        }
        .padding(SettingsLayout.sheetInset)
        .onAppear {
            if case .refusal = page.line {
                return
            }
            isRead = true
        }
    }
}

/// What is said beside the buttons.
private struct BrowserListLine: View {
    let line: BrowserListPage.Line?

    var body: some View {
        switch line {
        case let .always(text):
            Text(verbatim: text)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("browsers.line")
        case let .refusal(words):
            BrowserListRefusalLine(words: words)
                // Another refusal is another line, so it appears, and asks to be read.
                .id(words)
        case nil:
            Color.clear.frame(height: 0)
        }
    }
}

/// Why the last change did not happen. It asks for VoiceOver's focus as it appears: the button that was pressed says
/// nothing of it.
private struct BrowserListRefusalLine: View {
    let words: ActivityCellText

    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        Text(words.text)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(words.spoken)
            .readingFocus($isRead)
            .frameProbe("browsers.line")
            .onAppear { isRead = true }
    }
}

/// One app: its name, why it is there, what is still to be done for it, and where it is when that tells two apart.
///
/// The words are read as one element before the button. The Tab key leads to the button alone, and one row's button is
/// called as the next one's, so it says which app it is for, and where that is when the name does not tell.
private struct BrowserListRow: View {
    let row: BrowserListPage.Row
    let remove: String
    let canChange: Bool
    let press: @MainActor () -> Void

    var body: some View {
        HStack(spacing: SettingsLayout.rowSpacing) {
            words
                .frame(maxWidth: .infinity, alignment: .leading)
            if row.canRemove {
                Button(remove, action: press)
                    .buttonStyle(.sightPlain)
                    .fixedSize()
                    .disabled(!canChange)
                    .opacity(canChange ? 1 : WindowLayout.disabledSegmentOpacity)
                    .accessibilityValue([row.name.spoken, row.place?.spoken].compactMap(\.self).joined(separator: " "))
                    .frameProbe("browser.\(row.id).remove")
            }
        }
        .padding(.vertical, SettingsLayout.rowInsets.top)
        .padding(.horizontal, SettingsLayout.sheetInset)
        .frame(minHeight: SettingsLayout.rowHeight)
        .frameProbe("browser.\(row.id)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(row.name.text)
                .sightType(.body)
                .foregroundStyle(SightColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frameProbe("browser.\(row.id).name")
            line(row.reason, SightColor.ink2, probe: "reason")
            if let note = row.note {
                line(note, SightColor.ink, probe: "note")
            }
            if let place = row.place {
                // Both ends tell two places apart: the disk or folder it starts at, and the app's own name.
                Text(place.text)
                    .sightType(.dataSmall)
                    .foregroundStyle(SightColor.ink2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(Text(verbatim: String(place.text.characters)))
                    .frameProbe("browser.\(row.id).place")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(row.name.spoken)
        .accessibilityValue([row.reason, row.note, row.place?.spoken].compactMap(\.self).joined(separator: " "))
    }

    private func line(_ text: String, _ ink: Color, probe: String) -> some View {
        Text(verbatim: text)
            .sightType(.caption)
            .foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
            .frameProbe("browser.\(row.id).\(probe)")
    }
}
