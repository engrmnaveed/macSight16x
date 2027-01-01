// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
import Sparkle

/// Everything between the library's updater and Sight, for one updater: what the library says, as the reports of
/// `UpdateModel`, and what Sight answers, as the library wants it.
///
/// The library has two sides, and speaks on both. It asks a delegate what it may do and tells it what came of a check,
/// and it has a driver show a person how things go. Sight shows nothing here: the driver's side notes the answers that
/// the library waits for, and hands on what is new. **A result is reported from the delegate's side alone**, since the
/// driver's hears of it only when a person asked.
@MainActor
final class UpdateConversation: NSObject {
    /// A release that the library found, with what it waits to hear.
    struct Found {
        /// The version and the build number, as the list has them.
        let version: String
        let build: String
        /// What changed, where the list has it as plain text.
        let notes: String?
        /// Whether it can only be read about, and not fetched.
        let isOnlyNews: Bool
        /// Whether its installation has begun already, in an earlier run.
        let isReady: Bool
        let reply: (SPUUserUpdateChoice) -> Void
    }

    private let address: URL
    /// The preferences of the app that is updated.
    private let storage: any SettingsStorage

    /// Takes each report, until `close()`.
    private var report: (UpdateModel.Report) -> Void
    /// Whether a check that the library begins by itself is wanted.
    private let isAutomatic: () -> Bool
    /// The clock for a person's check and for the wait for a list that is not signed.
    private let now: () -> ContinuousClock.Instant

    private(set) var phase = UpdatePhase.checking
    private var isClosed = false
    private(set) var isInCheck = false
    private(set) var expired = false
    var limit: CheckLimit?
    /// For how long no list has been signed.
    private(set) var unsigned: UnsignedLists
    /// Keep what the list would change until the answer itself is in time.
    private var pending: (read: UpdateModel.Report, unsigned: UnsignedLists)?
    /// Whether the list that this check read is not signed and may not be read yet. The library goes on with it, and
    /// nothing of that is handed on.
    private var isListRefused = false
    /// The newest release of the list that this check read, where that is newer than the running one.
    private var listed: ListedRelease?
    private var found: Found?
    private var readyReply: ((SPUUserUpdateChoice) -> Void)?
    private var cancellation: (() -> Void)?
    /// Whether the download was stopped before the library had said how.
    private var isCancelled = false
    /// Whether this check was refused, so that nothing is said about it.
    private var isRefused = false
    private var received: Int64 = 0
    private var expected: Int64?
    /// The hundredth of the download that was last reported.
    private var reportedShare: Int64 = -1

    init(
        address: URL, storage: any SettingsStorage, report: @escaping (UpdateModel.Report) -> Void,
        isAutomatic: @escaping () -> Bool, now: @escaping () -> ContinuousClock.Instant,
        unsigned: UnsignedLists = UnsignedLists()
    ) {
        self.address = address
        self.storage = storage
        self.report = report
        self.isAutomatic = isAutomatic
        self.now = now
        self.unsigned = unsigned
    }

    /// Ends the conversation. The library can keep its updater for a moment after Sight let it go, and go on with what
    /// it had begun. It then may make no check, everything it asks is answered with a no, and nothing is handed on.
    func close() {
        isClosed = true
        report = { _ in }
        let cancelCheck = limit?.cancel
        limit = nil
        cancelCheck?()
        cancel()
        if readyReply != nil || found?.isReady == true {
            abandon()
        } else {
            putOff()
        }
    }

    // MARK: - A check the person asked for

    /// An answer can be first on the main actor after a wake. Check the clock there too. At the limit the wait
    /// wins, even if its task hasn't run. Take the cancellation away before calling back into the library.
    func isInTime() -> Bool {
        guard !isClosed, !expired else { return false }
        guard let deadline = limit?.deadline, now() >= deadline else { return true }
        let cancel = limit?.cancel
        limit = nil
        expired = isInCheck
        report(.failed(.noAnswer))
        if expired {
            cancel?()
        } else {
            // Still waiting to ask. No request went out, so there will be no end from the library.
            report(.ended)
        }
        return false
    }

    private func acceptAnswer() -> Bool {
        guard !isListRefused, isInTime() else { return false }
        limit = nil
        if let list = take(&pending) {
            unsigned = list.unsigned
            report(list.read)
        }
        return !isClosed
    }

    // MARK: - What Sight answers

    /// Leaves the release that was found. It is found again at the next check.
    func putOff() {
        answer(.dismiss)
    }

    /// Fetches the release that was found.
    func download() {
        isCancelled = false
        answer(.install)
    }

    /// Stops the download. Once it is whole this comes too late, and the library goes on to say that it is ready.
    func cancel() {
        isCancelled = true
        take(&cancellation)?()
    }

    /// Installs the release that is ready, whether the library just said so or found it ready.
    func installAndReopen() {
        phase = .installing
        answer(.install)
        take(&readyReply)?(.install)
    }

    /// Gives up the release that is ready. "Skip" is the library's word for it: "dismiss" would leave it to be
    /// installed when Sight quits. For one that was found ready the library also writes down a version to skip, which
    /// `end` takes away again.
    func abandon() {
        answer(.skip)
        take(&readyReply)?(.skip)
    }

    private func answer(_ choice: SPUUserUpdateChoice) {
        let waiting = found
        found = nil
        waiting?.reply(choice)
    }

    /// Takes what the library waits for out of its place: each answer is given once.
    private func take<Answer>(_ answer: inout Answer?) -> Answer? {
        defer { answer = nil }
        return answer
    }

    // MARK: - What the library says

    /// The library found a release. One whose version can't be read is no answer to a question about updates. One that
    /// can only be read about is out, and there is nothing to install. Both are left alone.
    func take(_ found: Found) {
        guard acceptAnswer() else { return found.reply(found.isReady ? .skip : .dismiss) }
        self.found = found
        let release = UpdateRelease(version: found.version, build: found.build)
        guard let release, !found.isOnlyNews else {
            report(release.map { .outOfReach($0, .notSaid, date: .now) } ?? .failed(.noAnswer))
            answer(found.isReady ? .skip : .dismiss)
            return
        }
        let offer = UpdateOffer(
            release: release, notes: UpdateNotes(ObservedString(found.notes ?? "")), isReady: found.isReady,
            beyond: listed?.release.flatMap { $0.isNewer(than: release) ? $0 : nil }
        )
        report(.found(offer, date: .now))
    }

    /// More of the new version is here. The library says so for every piece, and a report is made for each hundredth.
    /// Without a length to measure it by, one is made for each megabyte.
    private func take(received count: UInt64) {
        received += min(Int64(clamping: count), Int64.max - received)
        let hundredth = max((expected ?? 0) / 100, expected == nil ? 1_000_000 : 1)
        guard received / hundredth != reportedShare else { return }
        reportedShare = received / hundredth
        report(.progressed(.downloading(received: received, expected: expected)))
    }

    /// The library is done with a check or an update, however it went.
    private func end() {
        // A refused daily check cannot take away a question still waiting for the library.
        guard !isRefused, !(isClosed && expired) else { return }
        limit = nil
        pending = nil
        isInCheck = false
        UpdatePreferences.clean(storage)
        isListRefused = false
        listed = nil
        found = nil
        readyReply = nil
        cancellation = nil
        phase = .checking
        report(.ended)
    }
}

// MARK: - What the library asks and tells

extension UpdateConversation: SPUUpdaterDelegate {
    /// The library looks for an address in the preferences before the app's own file, and here before either.
    func feedURLString(for _: SPUUpdater) -> String? {
        address.absoluteString
    }

    /// Nothing is added to the address, whatever a preference says.
    func feedParameters(for _: SPUUpdater, sendingSystemProfile _: Bool) -> [[String: String]] {
        []
    }

    func allowedSystemProfileKeys(for _: SPUUpdater) -> [String]? {
        []
    }

    /// The first run and Settings ask, in Sight's own words.
    func updaterShouldPromptForPermissionToCheck(forUpdates _: SPUUpdater) -> Bool {
        false
    }

    /// Text that lies at another address would be one more request.
    func updater(_: SPUUpdater, shouldDownloadReleaseNotesForUpdate _: SUAppcastItem) -> Bool {
        false
    }

    /// Every check comes through here before anything is asked. One that the library begins by itself is refused where
    /// the switch was turned off a moment ago, and every one once Sight has let the updater go.
    func updater(_: SPUUpdater, mayPerform check: SPUUpdateCheck) throws {
        phase = .checking
        let isThePersons = check == .updates
        isRefused = isClosed || expired || !(isThePersons || (check == .updatesInBackground && isAutomatic()))
        guard !isRefused else { throw Refusal() }
        isInCheck = true
        guard !isThePersons else { return }
        limit = nil
        report(.began)
    }

    /// Why a check was not made.
    private struct Refusal: Error {}

    /// The library has read the list. It also reads one that is not signed where a day in the preferences says that
    /// none was for 20 days, and anybody can write that day: such a list waits here by Sight's own count
    /// (`UnsignedLists`).
    ///
    /// The library leaves some releases out before it looks for a newer one, and says nothing of them
    /// (docs/engineering/updates.md §4.4), so Sight looks for itself what the list has.
    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        loaded(isSigned: appcast.signingValidationStatus == .succeeded) {
            let running = updater.hostBundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            listed = running.flatMap { ListedRelease.newest(in: appcast, above: $0) }
            return ListedRelease.newestNamed(in: appcast)
        }
    }

    func loaded(isSigned: Bool, newest: () -> UpdateRelease?) {
        guard isInTime() else { return }
        var history = unsigned
        if isSigned {
            history.sawSigned()
        } else if !history.sawUnsigned(at: now()) {
            guard acceptAnswer() else { return }
            unsigned = history
            isListRefused = true
            report(.failed(.listNotSigned))
            return
        }
        let read = UpdateModel.Report.read(newest: newest(), isSigned: isSigned)
        if limit != nil {
            pending = (read, history)
        } else {
            unsigned = history
            report(read)
        }
    }

    /// The library has nothing to offer. That is not always because nothing newer is out.
    func updaterDidNotFindUpdate(_: SPUUpdater, error: any Error) {
        guard acceptAnswer() else { return }
        report(UpdateModel.Report(nothingOffered: error, listed: listed, date: .now))
    }

    func updater(_: SPUUpdater, didAbortWithError error: any Error) {
        guard !isRefused, let fault = UpdateFault(error, during: phase), acceptAnswer() else { return }
        if fault == .listNotSigned {
            // The library refused it by itself. The wait begins with the first of them.
            unsigned.sawUnsigned(at: now())
        }
        report(.failed(fault))
    }

    func updater(_: SPUUpdater, didFinishUpdateCycleFor _: SPUUpdateCheck, error _: (any Error)?) {
        end()
    }
}

// MARK: - What the library would show

extension UpdateConversation: SPUUserDriver {
    /// Never asked, since the delegate says so. Should it be, the setting stays what it is.
    func show(_: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: isAutomatic(), sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        guard !isClosed, !expired else { return cancellation() }
        limit?.cancel = cancellation
    }

    func showUpdateFound(
        with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        take(Found(
            version: item.displayVersionString, build: item.versionString,
            notes: item.itemDescriptionFormat == "plain-text" ? item.itemDescription : nil,
            isOnlyNews: item.isInformationOnlyUpdate, isReady: state.stage == .installing, reply: reply
        ))
    }

    func showUpdateReleaseNotes(with _: SPUDownloadData) {}

    func showUpdateReleaseNotesFailedToDownloadWithError(_: any Error) {}

    func showUpdateNotFoundWithError(_: any Error, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdaterError(_: any Error, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        guard !isCancelled, !isClosed, !expired else { return cancellation() }
        phase = .downloading
        (received, expected, reportedShare) = (0, nil, -1)
        self.cancellation = cancellation
        report(.progressed(.downloading(received: 0, expected: nil)))
    }

    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) {
        expected = length == 0 ? nil : Int64(clamping: length)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        take(received: length)
    }

    func showDownloadDidStartExtractingUpdate() {
        phase = .unpacking
        cancellation = nil
        report(.progressed(.unpacking))
    }

    func showExtractionReceivedProgress(_: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard !isClosed, !expired else { return reply(.skip) }
        readyReply = reply
        report(.ready)
    }

    func showInstallingUpdate(
        withApplicationTerminated _: Bool, retryTerminatingApplication _: @escaping () -> Void
    ) {
        phase = .installing
        report(.progressed(.installing))
    }

    func showUpdateInstalledAndRelaunched(_: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func dismissUpdateInstallation() {}
}
