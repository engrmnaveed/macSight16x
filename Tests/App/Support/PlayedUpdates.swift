// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import Testing

extension AppUpdates {
    /// The updates of a made-up copy that may be updated from inside: in any other a press does nothing. The updater is
    /// played, so nothing asks the network, and what it says is kept nowhere.
    static func played(by updater: PlayedUpdater, showWindow: @escaping @MainActor () -> Void) throws -> AppUpdates {
        try AppUpdates(
            setup: UpdateSetup(
                launch: .live,
                running: #require(UpdateRelease(version: "1.0.0", build: "3")),
                hasAddressAndKey: true,
                isInApplications: true,
                macOS: #require(UpdateMacOS("26.4.0"))
            ),
            isTold: false,
            answers: UpdateAnswerStore(storage: KeepsNothing()),
            acts: Acts(showWindow: showWindow, closeWindow: {}, openDownloadPage: {}, sayAnswer: {}),
            now: { Date(timeIntervalSinceReferenceDate: 0) },
            makeService: { updater }
        )
    }
}

/// An updater that notes what it is asked for, and does none of it.
@MainActor
final class PlayedUpdater: UpdaterService {
    var report: @MainActor (UpdateModel.Report) -> Void = { _ in }
    let isAutomatic = true
    /// What it was asked for, in order.
    private(set) var calls: [String] = []

    func mayReplaceApp() -> Bool {
        calls.append("mayReplaceApp")
        return false
    }

    func start() {
        calls.append("start")
    }

    func stop() {
        calls.append("stop")
    }

    func setAutomatic(_: Bool) {
        calls.append("setAutomatic")
    }

    var checkTime: ContinuousClock.Instant {
        .now
    }

    func check(since _: ContinuousClock.Instant) {
        calls.append("check")
    }

    func putOff() {
        calls.append("putOff")
    }

    func download() {
        calls.append("download")
    }

    func cancel() {
        calls.append("cancel")
    }

    func installAndReopen() {
        calls.append("installAndReopen")
    }

    func abandon() {
        calls.append("abandon")
    }
}

/// A place for settings that has none, and keeps none.
@MainActor
private final class KeepsNothing: SettingsStorage {
    func setting(forKey _: String) -> SettingValue? {
        nil
    }

    func keep(_: SettingValue?, forKey _: String) {}
}
