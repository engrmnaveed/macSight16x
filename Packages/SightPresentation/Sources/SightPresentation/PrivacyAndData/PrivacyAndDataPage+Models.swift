// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// What the two models of the tab for privacy and data say, as the values that its view draws (M6-16;
/// docs/engineering/views.md §20.7). Every word is `SightExplain`'s.
@MainActor
public extension PrivacyAndDataPage {
    /// Makes the page.
    ///
    /// - Parameters:
    ///   - deleting: The row "Delete everything".
    ///   - browsers: The list of apps treated as browsers.
    ///   - checks: How this copy of Sight checks for updates.
    ///   - now: The time, which the row's line speaks from.
    ///   - formatter: How numbers and times are written.
    init(
        deleting: DeleteEverythingModel,
        browsers: BrowserListModel,
        checks: WhatLeaves.UpdateChecks,
        now: Date,
        formatter: SightFormatter
    ) {
        self.init(
            keeping: Keeping(
                title: PrivacyAndDataText.keeping,
                times: KeepingRow.rows(formatter: formatter).map { Fact(title: $0.title, text: $0.text) },
                note: PrivacyAndDataText.keepingNote
            ),
            yourData: Act(
                title: PrivacyAndDataText.yourData,
                name: DeleteEverythingText.rowTitle,
                caption: DeleteEverythingText.rowCaption,
                status: deleting.line(now: now, formatter: formatter),
                button: DeleteEverythingText.rowButton,
                isEnabled: deleting.canAsk
            ),
            browsers: Act(
                title: PrivacyAndDataText.browsers,
                name: BrowserListText.rowTitle,
                caption: BrowserListText.rowCaption(browsers.browsers, formatter: formatter),
                status: browsers.deletion?.stage == .deleting && !browsers.isDemo ? BrowserListText.deleting : nil,
                button: BrowserListText.rowButton,
                isEnabled: browsers.canOpen
            ),
            requests: Requests(WhatLeaves(checks)),
            footer: PrivacyAndDataText.footer
        )
    }
}

private extension PrivacyAndDataPage.Requests {
    init(_ leaves: WhatLeaves) {
        self.init(
            title: PrivacyAndDataText.whatLeaves,
            items: leaves.items.map { PrivacyAndDataPage.Fact(title: $0.title, text: $0.text) },
            ending: leaves.ending,
            note: leaves.note
        )
    }
}

public extension DeleteEverythingModel {
    /// The question before everything is deleted, or `nil` while it is not asked.
    var settingsQuestion: SettingsQuestion? {
        guard stage == .asking else { return nil }
        let question = DeleteEverythingQuestion()
        return SettingsQuestion(
            .deletingEverything,
            title: ActivityCellText(text: question.title, names: [], spoken: question.title, style: .heading),
            lines: question.lines,
            confirm: question.confirm,
            cancel: question.cancel
        )
    }
}

@MainActor
public extension PrivacyAndDataActions {
    /// Makes the actions, each the model's own.
    init(deleting: DeleteEverythingModel, browsers: BrowserListModel) {
        self.init(
            deleting: Deleting(ask: deleting.ask, confirm: deleting.confirm, cancel: deleting.cancel),
            browsers: BrowserListActions(
                add: browsers.add,
                remove: { browsers.remove(ListedBrowser.Key($0)) },
                confirm: browsers.confirm,
                cancel: browsers.cancel,
                closed: browsers.closed,
                opened: browsers.opened
            )
        )
    }
}
