// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightExplain

/// Joins the model of updates with the updater and the app: it takes what happens, one event after the other, and has
/// each step the model gives carried out, in its order (M6-02).
///
/// It decides nothing itself. The app makes one, tells it what the person does and that it was opened, and shows what
/// `model` says.
///
/// **No updater is even made** in demo mode, in a test, in a copy built from source, or in one that has not been moved
/// to Applications.
@MainActor
@Observable
public final class AppUpdates {
    /// What the app does itself when the model asks for it.
    public struct Acts {
        let showWindow: @MainActor () -> Void
        let closeWindow: @MainActor () -> Void
        let openDownloadPage: @MainActor () -> Void
        let sayAnswer: @MainActor () -> Void

        /// Names what opens the update window or brings it to the front, what closes it, what opens the page that new
        /// versions are downloaded from, and what has VoiceOver say the row in Settings.
        public init(
            showWindow: @escaping @MainActor () -> Void, closeWindow: @escaping @MainActor () -> Void,
            openDownloadPage: @escaping @MainActor () -> Void, sayAnswer: @escaping @MainActor () -> Void
        ) {
            self.showWindow = showWindow
            self.closeWindow = closeWindow
            self.openDownloadPage = openDownloadPage
            self.sayAnswer = sayAnswer
        }
    }

    /// What Sight knows about its updates, for whatever shows it.
    public private(set) var model: UpdateModel

    @ObservationIgnored private let service: (any UpdaterService)?
    @ObservationIgnored private let answers: UpdateAnswerStore
    @ObservationIgnored private let acts: Acts
    @ObservationIgnored private let now: @MainActor () -> Date

    /// Events that came while an earlier one was being dealt with. The updater can say something from inside a call,
    /// and closing the window says that it was closed.
    @ObservationIgnored private var events: [(UpdateModel.Event, ContinuousClock.Instant)] = []
    @ObservationIgnored private var isAtWork = false
    /// A press that must wait for the last check's end keeps its time until the model asks or takes it back.
    @ObservationIgnored private var waitingSince: ContinuousClock.Instant?

    /// Ends the wait of `stopUpdates(within:)`.
    @ObservationIgnored private var atRest: AsyncStream<Void>.Continuation?

    /// Makes the updates of one run of the app, and starts nothing. `isTold` is whether the first run was left in an
    /// earlier run, or counts as left. `sample` is what demo mode shows in the place of an answer. `now` is the clock
    /// that says how long an offer was there. `makeService` makes the updater, and is asked only where this copy may be
    /// updated from inside; where it gives none, the copy says that it doesn't check.
    public init(
        setup: UpdateSetup, isTold: Bool, answers: UpdateAnswerStore, sample: UpdateAnswer? = nil, acts: Acts,
        now: @escaping @MainActor () -> Date, makeService: () -> (any UpdaterService)?
    ) {
        self.now = now
        let service = setup.mayAsk ? makeService() : nil
        let isWithout = setup.mayAsk && service == nil
        self.service = service
        self.answers = answers
        self.acts = acts
        let kept = service == nil ? nil : answers.read()
        model = UpdateModel(
            setup: UpdateSetup(
                launch: setup.launch, running: setup.running,
                hasAddressAndKey: setup.hasAddressAndKey && !isWithout, isInApplications: setup.isInApplications,
                macOS: setup.macOS
            ),
            isTold: isTold, isAutomatic: service?.isAutomatic ?? true, answer: setup.launch == .demo ? sample : kept
        )
        service?.report = { [weak self] in self?.handle(.updater($0)) }
    }

    /// Takes one thing that happened, and carries out what follows from it.
    public func handle(_ event: UpdateModel.Event) {
        events.append((event, service?.checkTime ?? .now))
        guard !isAtWork else { return }
        isAtWork = true
        while !events.isEmpty {
            let (next, arrived) = events.removeFirst()
            let press = waitingSince ?? arrived
            let steps = model.handle(next)
            waitingSince = model.isWaiting ? press : nil
            for step in steps {
                carryOut(step, since: press)
            }
        }
        isAtWork = false
        if model.session == .none {
            atRest?.finish()
            atRest = nil
        }
    }

    /// Takes a press of a button of the update window, of the row in Settings, of a menu's line or of Glance's.
    public func press(_ action: UpdateAction) {
        switch action {
        case .checkNow: handle(.pressedCheckNow)
        case .update, .tryAgain: handle(.pressedUpdate)
        case .updateAndReopen: agree()
        case .notNow, .cancel, .close: handle(.closedWindow)
        case .openDownloadPage: handle(.pressedDownloadPage)
        }
    }

    /// The person pressed the button of the row in Settings: does what it says at that moment.
    public func pressSettingsRow() {
        if let action = model.settingsAction {
            press(action)
        }
    }

    /// The update window has just drawn an offer, or came to the front. An offer that is in it can be read from now on.
    public func showedOffer() {
        handle(.showedOffer(date: now()))
    }

    /// The person pressed "Update and reopen": looks whether this account may replace the app, and goes on or says so.
    /// Sooner than the offer can have been read (`UpdateModel.isArmed(at:)`) nothing happens.
    private func agree() {
        let date = now()
        guard model.isArmed(at: date) else { return }
        handle(.agreed(mayReplace: service?.mayReplaceApp() ?? false, date: date))
    }

    private func carryOut(_ step: UpdateModel.Step, since press: ContinuousClock.Instant) {
        switch step {
        case .start: service?.start()
        case .stop: service?.stop()
        case let .setAutomatic(isAutomatic): service?.setAutomatic(isAutomatic)
        case .check: service?.check(since: press)
        case .putOff, .download, .cancel, .installAndReopen, .abandon: carryOutUpdate(step)
        case let .keep(answer): answers.keep(answer)
        case .showWindow, .closeWindow, .openDownloadPage, .sayAnswer: act(step)
        }
    }

    private func carryOutUpdate(_ step: UpdateModel.Step) {
        switch step {
        case .putOff: service?.putOff()
        case .download: service?.download()
        case .cancel: service?.cancel()
        case .installAndReopen: service?.installAndReopen()
        case .abandon: service?.abandon()
        default: break
        }
    }

    private func act(_ step: UpdateModel.Step) {
        switch step {
        case .showWindow: acts.showWindow()
        case .closeWindow: acts.closeWindow()
        case .openDownloadPage: acts.openDownloadPage()
        case .sayAnswer: acts.sayAnswer()
        default: break
        }
    }

    // MARK: - For an uninstall

    /// Where an update is, as `UninstallParts.updateStage()` asks.
    public var uninstallStage: UninstallUpdateStage {
        model.uninstallStage
    }

    /// Ends what is under way and starts nothing new, and says whether nothing is under way any more, as
    /// `UninstallParts.stopUpdates(within:)` demands.
    ///
    /// It answers `false` for an update that is being installed, and for one that is still being unpacked when the
    /// limit has passed. The caller then calls `resumeUpdates()`, and that update goes on: the person agreed to it. It
    /// ends soon after its task is cancelled, and saves nothing.
    public func stopUpdates(within limit: Duration) async -> Bool {
        handle(.stopped)
        guard model.isStopped else { return model.session == .none }
        await waitForRest(within: limit)
        return model.isStopped && model.session == .none
    }

    /// Lets updates go on, since Sight stays. It does nothing where they were never stopped.
    public func resumeUpdates() {
        handle(.resumed)
    }

    private func waitForRest(within limit: Duration) async {
        guard model.session != .none else { return }
        let (rest, continuation) = AsyncStream<Void>.makeStream()
        atRest = continuation
        let timeout = Task {
            try? await Task.sleep(for: limit)
            continuation.finish()
        }
        // Nothing is ever sent: it ends when the stream does, or when this task is cancelled.
        for await _ in rest {}
        timeout.cancel()
    }
}
