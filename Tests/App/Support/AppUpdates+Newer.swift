// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import Testing

extension AppUpdates {
    /// The updates of demo mode with a newer version known. The app's own demo knows of none, so Glance has no line for
    /// one there.
    ///
    /// Demo mode has no updater, so nothing is asked, and what would make one fails the test if it is called.
    static func knowingOfANewerVersion() throws -> AppUpdates {
        let running = try #require(UpdateRelease(version: "1.0.0", build: "100"))
        let newer = try #require(UpdateRelease(version: "1.1.0", build: "110"))
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        return try AppUpdates(
            setup: UpdateSetup(
                launch: .demo, running: running, hasAddressAndKey: true, isInApplications: true,
                macOS: #require(UpdateMacOS("26.0"))
            ),
            isTold: false,
            answers: UpdateAnswerStore(storage: KeepsNothing()),
            sample: UpdateAnswer(date: now, newest: newer),
            acts: Acts(showWindow: {}, closeWindow: {}, openDownloadPage: {}, sayAnswer: {}),
            now: { now },
            makeService: {
                Issue.record("demo mode made an updater")
                return nil
            }
        )
    }
}
