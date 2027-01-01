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

    private var updater: SPUUpdater?
    private var conversation: UpdateConversation?
    private var isStarted = false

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

    /// Makes the updater of an app at another place, for the tests, with that app's preferences. `now` is the clock
    /// that the wait for a list that is not signed goes by (`UnsignedLists`).
    init(
        bundle: Bundle, address: URL, version: UpdateVersion, storage: any SettingsStorage,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.bundle = bundle
        self.address = address
        self.version = version
        self.storage = storage
        self.now = now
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

    /// Starts the updater.
    public func start() {
        guard updater == nil else { return }
        UpdateRequest.keepNothing(from: address)
        UpdatePreferences.clean(storage)
        let conversation = UpdateConversation(
            address: address, storage: storage,
            report: { [weak self] in self?.report($0) },
            isAutomatic: { [weak self] in self?.isAutomatic ?? false },
            // Its answer will do for the question that waits.
            beganByItself: { [weak self] in self?.isAsking = false },
            now: now
        )
        let updater = SPUUpdater(
            hostBundle: bundle, applicationBundle: bundle, userDriver: conversation, delegate: conversation
        )
        updater.userAgentString = UpdateRequest.userAgent(version)
        updater.httpHeaders = UpdateRequest.headers
        self.updater = updater
        self.conversation = conversation
        do {
            try updater.start()
            isStarted = true
        } catch {
            couldNotStart()
            return
        }
        readiness = updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            // The library says that it can a moment before it does, so the question goes out in the next turn.
            Task { @MainActor in self?.askIfPossible() }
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

    /// Lets the updater go when Sight quits or is about to be removed. Sight hears nothing more and starts nothing
    /// through it. The library can go on receiving an answer until the transfer ends or Sight quits.
    public func stop() {
        conversation?.close()
        readiness = nil
        isAsking = false
        isStarted = false
        updater = nil
        conversation = nil
    }

    // MARK: - Asking

    /// Asks the list of versions. While the library looks after itself between two checks it takes no question, and
    /// would drop this one, so the question waits until it does.
    public func check() {
        guard isStarted else {
            report(.failed(.noAnswer))
            report(.ended)
            return
        }
        isAsking = true
        askIfPossible()
    }

    /// Whether the library is at something: a check, an update, or looking after itself in between.
    var isBusy: Bool {
        updater?.sessionInProgress ?? false
    }

    private func askIfPossible() {
        guard isAsking, !isBusy, let updater, updater.canCheckForUpdates else { return }
        isAsking = false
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
