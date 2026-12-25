// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import Testing

extension AppUpdates {
    /// The updates of demo mode with a newer version known. The app's own demo knows of none, so Glance has no line for
    /// one there.
    ///
    /// Nothing is asked, kept or read: demo mode has no updater, and what would make one, and the place an answer is
    /// kept in, fail the test if they are used.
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
            answers: UpdateAnswerStore(storage: NoStorage()),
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

/// A place for settings that nobody may use.
private final class NoStorage: SettingsStorage {
    func setting(forKey _: String) -> SettingValue? {
        Issue.record("a setting was read")
        return nil
    }

    func keep(_: SettingValue?, forKey _: String) {
        Issue.record("a setting was kept")
    }
}
