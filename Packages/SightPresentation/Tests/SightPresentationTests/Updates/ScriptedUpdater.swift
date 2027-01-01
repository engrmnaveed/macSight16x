// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
@testable import SightPresentation

/// One copy of Sight with everything about it made up: its updater, its window, its page and what it keeps.
@MainActor
struct UpdateCopy {
    let updates: AppUpdates
    let mac: ScriptedUpdater
    let answers: UpdateAnswerStore
    let isMade: Bool

    /// Makes a copy that keeps its answers in memory, for as long as `body` runs.
    static func with(
        _ setup: UpdateSetup = UpdateFixtures.setup(), isTold: Bool = true, isAutomatic: Bool = true,
        hasUpdater: Bool = true, kept: UpdateAnswer? = nil, sample: UpdateAnswer? = nil,
        _ body: (UpdateCopy) async throws -> Void
    ) async throws {
        let answers = UpdateAnswerStore(storage: ScriptedStorage())
        if let kept {
            answers.keep(kept)
        }
        let mac = ScriptedUpdater(isAutomatic: isAutomatic)
        var isMade = false
        let updates = AppUpdates(
            setup: setup, isTold: isTold, answers: answers, sample: sample,
            acts: .init(
                showWindow: { mac.calls.append(.showWindow) },
                closeWindow: { mac.closeWindow() },
                openDownloadPage: { mac.calls.append(.openDownloadPage) },
                sayAnswer: { mac.calls.append(.sayAnswer) }
            ),
            now: { mac.now },
            makeService: {
                isMade = true
                return hasUpdater ? mac : nil
            }
        )
        mac.updates = updates
        try await body(UpdateCopy(updates: updates, mac: mac, answers: answers, isMade: isMade))
    }

    /// The person agreed to a newer version, and it is being downloaded.
    func beginDownload() {
        updates.handle(.launched)
        updates.handle(.pressedUpdate)
        mac.report(.found(UpdateFixtures.offer, date: UpdateFixtures.now))
        mac.mayReplace = true
        updates.handle(.readOffer)
        updates.press(.updateAndReopen)
    }
}

/// An updater, a window and a page that are made up: it notes each call, and answers as a test says.
@MainActor
final class ScriptedUpdater: UpdaterService {
    /// What was called, in order.
    enum Call: Equatable {
        case start, stop, check, putOff, download, cancel, installAndReopen, abandon
        case setAutomatic(Bool)
        case showWindow, closeWindow, openDownloadPage, sayAnswer
    }

    var report: @MainActor (UpdateModel.Report) -> Void = { _ in }
    var calls: [Call] = []
    private(set) var isAutomatic: Bool

    /// The time on this Mac.
    var now = UpdateFixtures.now
    var checkTime = ContinuousClock.now
    var askedAt: ContinuousClock.Instant?

    /// What it says from inside a check.
    var answersAtOnce: [UpdateModel.Report] = []
    /// What it says a moment after a download was stopped, and after an update was given up.
    var answersToCancel: [UpdateModel.Report] = []
    var answersToAbandon: [UpdateModel.Report] = []

    var mayReplace = false
    private(set) var looks = 0

    /// Told when the window closes, as the app's window tells it.
    weak var updates: AppUpdates?

    init(isAutomatic: Bool) {
        self.isAutomatic = isAutomatic
    }

    func mayReplaceApp() -> Bool {
        looks += 1
        return mayReplace
    }

    func start() {
        calls.append(.start)
    }

    func stop() {
        calls.append(.stop)
    }

    func setAutomatic(_ isAutomatic: Bool) {
        calls.append(.setAutomatic(isAutomatic))
        self.isAutomatic = isAutomatic
    }

    func check(since press: ContinuousClock.Instant) {
        askedAt = press
        calls.append(.check)
        answersAtOnce.forEach(report)
    }

    func putOff() {
        calls.append(.putOff)
    }

    func download() {
        calls.append(.download)
    }

    func cancel() {
        calls.append(.cancel)
        sayLater(answersToCancel)
    }

    func installAndReopen() {
        calls.append(.installAndReopen)
    }

    func abandon() {
        calls.append(.abandon)
        sayLater(answersToAbandon)
    }

    func closeWindow() {
        calls.append(.closeWindow)
        updates?.handle(.closedWindow)
    }

    private func sayLater(_ reports: [UpdateModel.Report]) {
        guard !reports.isEmpty else { return }
        Task {
            reports.forEach(report)
        }
    }
}
