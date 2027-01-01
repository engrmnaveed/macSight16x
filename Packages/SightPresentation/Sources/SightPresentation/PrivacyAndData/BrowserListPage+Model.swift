// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightUI

/// What the list of browsers says, as the values that its sheet draws (M6-16; docs/engineering/views.md §20.7).
public extension BrowserListModel {
    /// The sheet's page. While the list is not known it has no row, and where it could not be read it says so.
    func page(_ context: SentenceContext) -> BrowserListPage {
        BrowserListPage(
            title: BrowserListText.sheetTitle,
            caption: BrowserListText.sheetCaption,
            rows: BrowserRow.rows(browsers ?? [], context: context).map(BrowserListPage.Row.init),
            line: line(context),
            buttons: BrowserListPage.Buttons(
                add: BrowserListText.add, remove: BrowserListText.remove, done: BrowserListText.done
            ),
            canChange: canChange,
            question: settingsQuestion(context)
        )
    }

    private func line(_ context: SentenceContext) -> BrowserListPage.Line? {
        guard !isDemo else { return .always(BrowserListText.demoMode) }
        if deletion?.isSecondCopy == true {
            return .always(RecordingNotice.anotherCopy.line)
        }
        guard !isUnreadable else { return .always(BrowserListText.unreadable) }
        let context = context.reserving(browsers ?? [])
        return refusal.map { .refusal(ActivityCellText($0.sentence(context), style: .caption)) }
    }

    private func settingsQuestion(_ context: SentenceContext) -> SettingsQuestion? {
        let kind: SettingsQuestion.Kind
        switch stage {
        case .adding: kind = .addingABrowser
        case .removing: kind = .removingABrowser
        case .list, .choosing, .changing: return nil
        }
        return question(context).map { question in
            SettingsQuestion(
                kind,
                title: ActivityCellText(question.title, style: .heading),
                lines: question.lines,
                confirm: question.confirm,
                cancel: question.cancel
            )
        }
    }
}

private extension BrowserListPage.Row {
    init(_ row: BrowserRow) {
        self.init(
            id: row.id.number,
            name: ActivityCellText(row.name),
            reason: row.reason,
            note: row.note,
            place: row.place.map { ActivityCellText($0, style: .dataSmall) },
            canRemove: row.canRemove
        )
    }
}
