// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// The Privacy and data tab, joined to demo mode's row and list. Live mode has no such tab yet
/// (docs/engineering/views.md §20.7).
struct PrivacyAndDataSettings: View {
    let demo: DemoPrivacyAndData
    let now: @Sendable () -> Date
    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        TimedContent(now: now) { time in
            PrivacyAndDataView(
                PrivacyAndDataPage(
                    deleting: demo.deleting, browsers: demo.browsers, checks: .demoMode, now: time, formatter: formatter
                ),
                question: demo.deleting.settingsQuestion,
                browsers: demo.browsers.page(demo.day.context.sentences),
                actions: PrivacyAndDataActions(deleting: demo.deleting, browsers: demo.browsers)
            )
        }
    }
}

/// What demo mode's Privacy and data tab shows: a row that deletes nothing, and a list of apps that can't be changed.
/// Neither reaches a record, a list or a file of the person's.
@MainActor
struct DemoPrivacyAndData {
    let deleting = DeleteEverythingModel(eraser: nil)
    let browsers = BrowserListModel(demo: DemoBrowsers.list)

    /// The sample day, for what the names in the list are written with. It is asked when the tab is first drawn.
    let day: DemoDay
}
