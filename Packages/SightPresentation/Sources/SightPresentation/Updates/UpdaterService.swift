// SPDX-License-Identifier: Apache-2.0

/// What asks for updates and puts them in place, with one call for each step that `UpdateModel` has for the updater.
///
/// The app's is the one around the update library (`SightUpdates`). Every test of the rules has a made-up one, so none
/// of them asks a server. What a real one has to keep to is in `docs/engineering/views.md` §19.1.
@MainActor
public protocol UpdaterService: AnyObject {
    /// Takes everything the updater says, in the order it says it. It can be called from inside any call below.
    var report: @MainActor (UpdateModel.Report) -> Void { get set }

    /// Whether the updater checks by itself once it is started. It keeps this setting, and nothing else does.
    var isAutomatic: Bool { get }

    /// Whether this account may replace the app where it stands, looked at now.
    func mayReplaceApp() -> Bool

    /// Starts the updater. Nothing else does, and before it nothing is asked.
    func start()

    /// Refuses new checks and reports nothing until the next start. Cancels a person's check. A daily check can
    /// keep receiving its answer, so the next start must rejoin it if it is still running.
    func stop()

    /// Stores whether the updater checks by itself.
    func setAutomatic(_ isAutomatic: Bool)

    /// The clock that measures the wait for a check, including time the Mac is asleep.
    var checkTime: ContinuousClock.Instant { get }

    /// Asks the list of versions, as soon as the updater can. The wait counts from the press that asked.
    func check(since press: ContinuousClock.Instant)

    /// Leaves the release that was found, to be found again at the next check.
    func putOff()

    /// Fetches the release that was found.
    func download()

    /// Stops the download.
    func cancel()

    /// Installs the release that is ready, and opens Sight again.
    func installAndReopen()

    /// Gives up the release that is ready, so that it is not installed when Sight quits either.
    func abandon()
}
