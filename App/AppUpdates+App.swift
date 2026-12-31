// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightExplain
import SightPresentation
import SightUpdates

/// Updates in the app that runs. The one file of the app that imports `SightUpdates`, and with it the update library.
extension AppUpdates {
    /// How long before "now" the sample answer of demo mode came, as E1 draws it.
    private static let sampleAge: TimeInterval = 3600

    /// Makes the updates of this run, and starts nothing. `nil` for an app whose own version can't be read.
    ///
    /// Demo mode shows a sample answer at the sample day's time, and neither reads nor keeps one.
    static func ofTheApp(isDemo: Bool, now: @escaping @Sendable () -> Date, acts: Acts) -> AppUpdates? {
        let setup = UpdateSetup(
            launch: isDemo ? .demo : .live, info: Bundle.main.infoDictionary ?? [:], isInApplications: AppPlace.lasts
        )
        guard let setup else { return nil }
        return AppUpdates(
            setup: setup,
            // The first run says when the person has been told what a check sends, in an earlier run too (M1-16). Until
            // then only their own press in Settings starts the updater, beside the sentence there.
            isTold: false,
            answers: UpdateAnswerStore(storage: UserDefaults.standard),
            sample: UpdateAnswer(date: now().addingTimeInterval(-sampleAge), newest: setup.running),
            acts: acts,
            now: now,
            makeService: { SparkleUpdater(storage: UserDefaults.standard) }
        )
    }

    /// The server that this copy asks for updates, which the help names, or `nil` for one that asks nobody.
    static var host: String? {
        UpdateSetup.host(info: Bundle.main.infoDictionary ?? [:])
    }

    /// Opens the page that new versions are downloaded from, in the person's browser.
    static func openDownloadPage() {
        if let page = URL(string: SightProduct.downloadPage) {
            NSWorkspace.shared.open(page)
        }
    }
}
