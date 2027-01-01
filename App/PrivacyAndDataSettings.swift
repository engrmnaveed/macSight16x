// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// The row and list live as long as the run. An act already admitted can outlive this window.
struct PrivacyAndDataSettings: View {
    let models: PrivacyModels
    let updates: AppUpdates?
    let now: @Sendable () -> Date
    @Environment(\.sightFormatter) private var formatter

    private var checks: WhatLeaves.UpdateChecks {
        if models.browsers.isDemo {
            return .demoMode
        }
        guard let model = updates?.model, model.setup.hasAddressAndKey else { return .builtFromSource }
        let title = UpdateText.checkAutomatically
        return model.isAutomatic ? .automatic(title: title, sentence: UpdateText.whatACheckSends) : .off(title: title)
    }

    var body: some View {
        TimedContent(now: now) { time in
            PrivacyAndDataView(
                PrivacyAndDataPage(
                    deleting: models.deleting, browsers: models.browsers, checks: checks,
                    now: time, formatter: formatter
                ),
                question: models.deleting.settingsQuestion,
                browsers: models.browsers.page(models.sentences),
                actions: PrivacyAndDataActions(deleting: models.deleting, browsers: models.browsers)
            )
        }
        .task {
            let active = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
            await models.refresh()
            for await _ in active {
                await models.refresh()
            }
        }
        .onDisappear {
            models.hide?()
            models.deleting.closed()
            models.browsers.closed()
        }
    }
}

@MainActor
final class PrivacyModels {
    let deleting: DeleteEverythingModel
    let browsers: BrowserListModel
    var show: (() -> Void)?
    var hide: (() -> Void)?
    private let context: () -> SentenceContext
    private(set) lazy var sentences = context()

    init(deleting: DeleteEverythingModel, browsers: BrowserListModel, context: @escaping () -> SentenceContext) {
        self.deleting = deleting
        self.browsers = browsers
        self.context = context
    }

    convenience init(day: DemoDay) {
        self.init(
            deleting: DeleteEverythingModel(eraser: nil), browsers: BrowserListModel(demo: DemoBrowsers.list),
            context: { day.context.sentences }
        )
    }

    func refresh() async {
        guard !Task.isCancelled else { return }
        show?()
        await deleting.refresh()
        guard !Task.isCancelled else { return }
        await browsers.refresh()
    }
}
