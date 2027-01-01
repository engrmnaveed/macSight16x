// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
import Sparkle

/// The updater of the app: the library, behind the seam that `UpdateModel` works through (M6-02).
///
/// **Nothing is asked before `start()`,** and only `AppUpdates` calls that, on a step of the model. Making one makes no
/// request. The first start asks at once and no setting of the library's holds that back, which is why the model
/// starts it only after the person was told what a check sends.
@MainActor
public final class SparkleUpdater: UpdaterService {
    /// Takes everything the updater says.
    public var report: @MainActor (UpdateModel.Report) -> Void = { _ in }

    private let bundle: Bundle
    private let address: URL
    private let version: UpdateVersion
    private let storage: any SettingsStorage
    private let now: () -> ContinuousClock.Instant
    private let sleep: @MainActor (ContinuousClock.Instant) async -> Void
    private let awake: () -> SuspendingClock.Instant
    private let sleepAwake: @MainActor (SuspendingClock.Instant) async -> Void

    private var updater: SPUUpdater?
    private(set) var conversation: UpdateConversation?
    private var unsigned = UnsignedLists()
    private var isStarted = false
    private var cancellationWait: Task<Void, Never>?

    /// Whether a check was asked for that the library can't take yet.
    private var isAsking = false
    private var readiness: NSKeyValueObservation?

    /// Makes the updater of the app that runs, or `nil` where the app was built without an address or a key. `storage`
    /// has to be the app's own preferences (`UserDefaults.standard`), since the library reads those.
    public convenience init?(storage: any SettingsStorage) {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let source = UpdateSource(info: info), let running = UpdateRelease(info: info) else { return nil }
        self.init(bundle: .main, address: source.address, version: running.version, storage: storage)
    }

    /// Makes the updater of an app at another place, for the tests, with that app's preferences and clock.
    init(
        bundle: Bundle, address: URL, version: UpdateVersion, storage: any SettingsStorage,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @MainActor (ContinuousClock.Instant) async -> Void = {
            try? await Task.sleep(until: $0, clock: .continuous)
        },
        awake: @escaping () -> SuspendingClock.Instant = { SuspendingClock().now },
        sleepAwake: @escaping @MainActor (SuspendingClock.Instant) async -> Void = {
            try? await Task.sleep(until: $0, clock: .suspending)
        }
    ) {
        self.bundle = bundle
        self.address = address
        self.version = version
        self.storage = storage
        self.now = now
        self.sleep = sleep
        self.awake = awake
        self.sleepAwake = sleepAwake
        // Before the library reads them.
        UpdatePreferences.clean(storage)
    }

    // MARK: - The setting

    /// Whether the updater checks by itself: the person's choice where there is one, else the app's own file.
    public var isAutomatic: Bool {
        let kept = UpdatePreferences.isOn(storage.setting(forKey: UpdatePreferences.isAutomatic))
        return kept ?? (bundle.object(forInfoDictionaryKey: UpdatePreferences.isAutomatic) as? Bool ?? false)
    }

    /// Stores whether the updater checks by itself. A started one follows.
    public func setAutomatic(_ isAutomatic: Bool) {
        if isStarted, let updater {
            updater.automaticallyChecksForUpdates = isAutomatic
        } else {
            storage.keep(.number(isAutomatic ? 1 : 0), forKey: UpdatePreferences.isAutomatic)
        }
    }

    /// Whether this account may replace the app where it stands.
    public func mayReplaceApp() -> Bool {
        UpdatePlace.mayReplace(bundle.bundleURL)
    }

    // MARK: - Starting and stopping

    /// If the daily answer is still coming in, the same updater will report it. Otherwise a fresh start lets
    /// Sparkle check whether another day has passed.
    public func start() {
        if let conversation, conversation.isPaused {
            if conversation.check == .updatesInBackground {
                conversation.isPaused = false
                report(.began)
                return
            }
            disconnect()
        }
        guard updater == nil else { return }
        UpdateRequest.keepNothing(from: address)
        makeUpdater()
    }

    private func makeUpdater() {
        UpdatePreferences.clean(storage)
        let conversation = UpdateConversation(
            address: address, storage: storage,
            report: { [weak self] in self?.receive($0) },
            isAutomatic: { [weak self] in self?.isAutomatic ?? false },
            now: now, unsigned: unsigned
        )
        let updater = SPUUpdater(
            hostBundle: bundle, applicationBundle: bundle, userDriver: conversation, delegate: conversation
        )
        updater.userAgentString = UpdateRequest.userAgent(version)
        updater.httpHeaders = UpdateRequest.headers
        self.updater = updater
        self.conversation = conversation
        startIfPossible()
    }

    /// A fresh updater may ask for the daily list as soon as it starts.
    private func startIfPossible() {
        guard !isStarted, cancellationWait == nil, let updater else { return }
        do {
            try updater.start()
            isStarted = true
        } catch {
            isAsking = false
            conversation?.limit = nil
            couldNotStart()
            return
        }
        readiness = updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            // The library says that it can a moment before it does, so the question goes out in the next turn.
            Task { @MainActor in self?.askIfPossible() }
        }
        askIfPossible()
    }

    /// The cancelled driver alone can release this wait. If its end never comes, count it as ended after
    /// five seconds with the Mac awake. Take the deadline now, even if the task starts a turn later.
    private func waitForEnd(of driver: UpdateConversation) {
        let deadline = awake() + .seconds(5)
        cancellationWait = Task { [sleepAwake] in
            await sleepAwake(deadline)
            guard !Task.isCancelled else { return }
            driver.finishCycle()
        }
        driver.afterCancellation = { [weak self] in
            self?.cancellationWait?.cancel()
            self?.cancellationWait = nil
            self?.startIfPossible()
        }
    }

    private func receive(_ word: UpdateModel.Report) {
        // A daily check that goes first answers a question still waiting for the library.
        if word == .began || word == .ended {
            isAsking = false
        }
        if word == .ended, let conversation, conversation.expired {
            // Sparkle's callbacks carry no check identifier. Give the next check a fresh delegate and driver
            // so a late end can reach only the closed conversation.
            disconnect()
            makeUpdater()
            guard isStarted else { return } // A failed start already reported the end.
        }
        report(word)
        if word == .failed(.noAnswer), let conversation, conversation.expired {
            // The cancellation follows as soon as this report returns.
            waitForEnd(of: conversation)
        }
    }

    /// The library refuses to work, for example with a key that is none. It would say nothing, so this counts as a
    /// check that failed. The updater stays, so that no second start is tried in this run: what is built into the app
    /// does not change. The library's own words stay out of the log, since they can name files of this Mac.
    private func couldNotStart() {
        SightLog(.updates).error("The updater could not start. No check for updates is made until the next start.")
        for word in [UpdateModel.Report.began, .failed(.noAnswer), .ended] {
            report(word)
        }
    }

    /// Stop reporting and refuse new checks. Only Sparkle's daily check has no cancellation. Keep its updater
    /// so that a failed uninstall cannot start a second transfer alongside it.
    public func stop() {
        if let conversation, conversation.check == .updatesInBackground {
            conversation.isPaused = true
            return
        }
        if let conversation, conversation.check == .updates, conversation.limit != nil {
            waitForEnd(of: conversation)
        }
        disconnect()
    }

    private func disconnect() {
        if let conversation {
            unsigned = conversation.unsigned
        }
        conversation?.close()
        readiness = nil
        isAsking = false
        isStarted = false
        updater = nil
        conversation = nil
    }

    // MARK: - Asking

    public var checkTime: ContinuousClock.Instant {
        now()
    }

    public func check() {
        check(since: now())
    }

    /// Asks the list of versions. While the library looks after itself between two checks it takes no question, and
    /// would drop this one, so the question waits until it does.
    public func check(since press: ContinuousClock.Instant) {
        guard conversation?.isPaused != true else { return }
        guard isStarted || cancellationWait != nil, let conversation else {
            report(.failed(.noAnswer))
            report(.ended)
            return
        }
        guard !isAsking, conversation.check == nil else { return }
        isAsking = true
        conversation.limit = CheckLimit(since: press, sleep: sleep) { [weak conversation] in
            _ = conversation?.isInTime()
        }
        askIfPossible()
    }

    /// Whether the library is at something: a check, an update, or looking after itself in between.
    var isBusy: Bool {
        updater?.sessionInProgress ?? false
    }

    var canAsk: Bool {
        isStarted && !isBusy && updater?.canCheckForUpdates == true
    }

    private func askIfPossible() {
        guard isAsking, canAsk, let updater, let conversation, conversation.isInTime() else { return }
        isAsking = false
        conversation.asked()
        updater.checkForUpdates()
    }

    // MARK: - Answering

    /// Leaves the release that was found.
    public func putOff() {
        conversation?.putOff()
    }

    /// Fetches the release that was found.
    public func download() {
        conversation?.download()
    }

    /// Stops the download.
    public func cancel() {
        conversation?.cancel()
    }

    /// Installs the release that is ready, and opens Sight again.
    public func installAndReopen() {
        conversation?.installAndReopen()
    }

    /// Gives up the release that is ready.
    public func abandon() {
        conversation?.abandon()
    }
}
