// SPDX-License-Identifier: Apache-2.0

import Observation
import SightCore
import SightExplain

/// Uninstalls Sight from inside the app, one step after the other (M6-03).
///
/// **The app goes last.** First what could bring Sight back is ended: an update under way, and opening at login. Then
/// everything stops, and what Sight recorded, its caches and its settings go, in that order. Whatever interrupts it, a
/// quit, a log-out or a crash, leaves either a Sight that works or nothing that looks like one. No mark is written that
/// an uninstall is under way: no step needs one, and it would be something more to remove.
///
/// **What a failure means.** Until everything has stopped nothing is removed, so a failure ends the uninstall and puts
/// back what it had turned off. If the record can't be deleted, the app and its settings stay, since nothing else
/// could delete it later or say so. After that it goes on, and the end names what is left.
///
/// **A record that is kept owes nothing.** Only a running Sight clears from the file what the person deleted earlier,
/// so that is done first. Something more can come to be owed after that, by the last batch that Sight writes as it
/// stops, so the stop answers for it too. Then nothing is removed, and the next start clears it. It is not finished
/// here: the store is closed by then, and a rebuild can take minutes with no window left to say so.
///
/// **A record behind a link** is not deleted: Sight can't know what else is where the link leads. It is looked for as
/// soon as the person has chosen to delete, before anything is touched, and once more before Sight begins to go. Where
/// they chose to keep it, a link matters only if the record did not open: then the disk that it leads to may be away.
/// **A record that is out of reach,** as with the disk of the whole Library away, is looked for at the same moments.
///
/// **A second copy of Sight** would go on writing, so it is looked for again right before Sight begins to go, and once
/// more after the stop, right before the first thing is removed. The limit: a copy that is opened after that last look
/// is not seen. What it writes then is its own, and "deleted" is said of what this copy deleted.
///
/// **Demo mode** asks the same question and is given no parts, so no answer in it removes anything.
@MainActor
@Observable
public final class Uninstaller {
    /// Where an uninstall is.
    public enum State: Sendable, Equatable {
        /// Nobody is uninstalling.
        case idle
        /// The question is asked, until it is answered. A view that shows it answers `.cancel` when it goes away for
        /// any other reason, such as its window closing: a question left standing keeps the next from being asked.
        case asking(UninstallQuestion)
        /// The person answered, and nothing is removed yet: it can be cancelled. `nil` when there is nothing to wait
        /// for that needs saying.
        case preparing(UninstallProgress?)
        /// It can't be cancelled any more.
        case removing
        /// It ended or did not start, and this is what the person reads.
        case ended(UninstallEnding, UninstallNotice)

        /// An ending, with its own words made now.
        fileprivate static func ended(_ ending: UninstallEnding) -> State {
            .ended(ending, UninstallNotice(ending))
        }
    }

    /// How long an update may take to come to a point where it can be cancelled.
    public nonisolated static let updateLimit = Duration.seconds(30)

    /// How long Sight may take to stop.
    public nonisolated static let stopLimit = Duration.seconds(10)

    /// Where the uninstall is.
    public private(set) var state = State.idle

    /// Whether Sight may open a window of its own: not once it is stopping, nor after it has.
    public var allowsWindows: Bool {
        switch state {
        case .idle, .asking, .preparing: true
        case .removing: false
        case let .ended(ending, _): !ending.hasStopped
        }
    }

    @ObservationIgnored private let parts: (any UninstallParts)?
    @ObservationIgnored private var app = UninstallApp.moves
    /// The look before the question, or the uninstall after it.
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    /// Makes an uninstaller that acts through `parts`, or demo mode's, which removes nothing, when it is `nil`.
    public init(parts: (any UninstallParts)?) {
        self.parts = parts
    }

    // MARK: - What the person does

    /// Asks the question, or says why an uninstall can't start. Nothing changes on this Mac.
    public func ask() {
        guard case .idle = state, task == nil else { return }
        guard let parts else {
            state = .asking(UninstallQuestion(app: app, isDemo: true))
            return
        }
        task = Task {
            defer { task = nil }
            // Nobody has chosen yet to delete the record, so where it lies does not matter here.
            if let reason = Self.reasonNotToStart(parts, keepsRecord: true) {
                state = .ended(reason)
                return
            }
            app = await parts.app()
            state = .asking(UninstallQuestion(app: app, isDemo: false))
        }
    }

    /// Takes the answer to the question that is asked. Any other is ignored, a second press of a button among them.
    public func answer(_ answer: UninstallQuestion.Answer) {
        guard case let .asking(question) = state,
              question.choices.contains(where: { $0.answer == answer && $0.isOffered })
        else { return }
        switch answer {
        case .cancel: state = .idle
        case .keepData: start(keepsRecord: true)
        case .deleteData: start(keepsRecord: false)
        }
    }

    /// Cancels the uninstall while nothing is removed yet. Later it does nothing.
    public func cancel() {
        guard case .preparing = state else { return }
        task?.cancel()
    }

    /// Closes the notice of an uninstall that did not start, or that stopped with Sight still running.
    public func closeNotice() {
        guard case let .ended(ending, _) = state, !ending.hasStopped else { return }
        state = .idle
    }

    // MARK: - The steps

    private func start(keepsRecord: Bool) {
        guard let parts else { return }
        state = .preparing(nil)
        task = Task {
            defer { task = nil }
            switch await prepare(parts, keepsRecord: keepsRecord) {
            case .cancelled:
                parts.resumeUpdates()
                state = .idle
            case let .stopped(reason):
                parts.resumeUpdates()
                state = .ended(reason)
            case let .ready(loginItemWasOn):
                state = await remove(parts, keepsRecord: keepsRecord, loginItemWasOn: loginItemWasOn)
            }
        }
    }

    /// What ending the things that could bring Sight back came to.
    private enum Preparation {
        case cancelled
        case stopped(UninstallEnding)
        case ready(loginItemWasOn: Bool)
    }

    /// Steps 1 to 3: the update, a deletion still owed to a record that is kept, and the login item. Nothing is
    /// removed, and Sight goes on running.
    private func prepare(_ parts: any UninstallParts, keepsRecord: Bool) async -> Preparation {
        // Looked at again, since the question may have stood for an hour.
        if let reason = Self.reasonNotToStart(parts, keepsRecord: keepsRecord) {
            return .stopped(reason)
        }
        if parts.updateStage() == .canBeCancelled {
            state = .preparing(.cancellingUpdate)
        }
        let updateHasStopped = await parts.stopUpdates(within: Self.updateLimit)
        guard !Task.isCancelled else { return .cancelled }
        guard updateHasStopped else { return .stopped(.updateUnderWay) }
        if keepsRecord, let interruption = await clearKeptRecord(parts) {
            return interruption
        }
        // The waits above can take minutes. Nothing is waited for between this look and `removing`.
        if let reason = Self.reasonNotToStart(parts, keepsRecord: keepsRecord) {
            return .stopped(reason)
        }
        state = .removing
        return switch await parts.turnOffLoginItem() {
        case .turnedOff: .ready(loginItemWasOn: true)
        case .wasOff, .wasUnknown: .ready(loginItemWasOn: false)
        case .stillOn: .stopped(.loginItemStillOn)
        }
    }

    /// Step 2: clears from a record that is kept what the person deleted earlier, since only a running Sight does, and
    /// the file would hold it for good. A record that did not open can't be cleared, nor said to need no clearing, so
    /// the uninstall stops. Gives back what ends the uninstall here, or `nil` to go on.
    private func clearKeptRecord(_ parts: any UninstallParts) async -> Preparation? {
        let isOwed = await parts.isEarlierDeletionOwed()
        guard !Task.isCancelled else { return .cancelled }
        switch isOwed {
        case .known(false): return nil
        case .unknown: return .stopped(Self.reasonNotOpen(parts))
        case .known(true): break
        }
        state = .preparing(.finishingEarlierDeletion)
        let isFinished = await parts.finishEarlierDeletion()
        guard !Task.isCancelled else { return .cancelled }
        return isFinished ? nil : .stopped(.earlierDeletionUnfinished)
    }

    /// What is said of a record that did not open. Deleting it instead is offered only where that can work: not through
    /// a link, and not on a disk that is away.
    private static func reasonNotOpen(_ parts: any UninstallParts) -> UninstallEnding {
        if let link = parts.recordLink() {
            return .linkedRecordNotOpen(link)
        }
        return parts.isRecordWithinReach() ? .recordNotOpen : .recordOutOfReach
    }

    /// Steps 4 to 8: everything stops, then the record, the caches, the settings and the app go. Gives back how it
    /// ended.
    private func remove(_ parts: any UninstallParts, keepsRecord: Bool, loginItemWasOn: Bool) async -> State {
        let stop = await parts.stopEverything(keepsRecord: keepsRecord, within: Self.stopLimit)
        if let ending = Self.reasonNotToRemove(parts, after: stop, keepsRecord: keepsRecord) {
            let isBack = loginItemWasOn ? await parts.turnOnLoginItem() : true
            return .ended(ending(!isBack))
        }
        let record: UninstallEnding.Record
        if keepsRecord {
            record = .kept
        } else {
            switch await parts.deleteRecord() {
            case .deleted: record = .deleted
            case .deletedButNotFolder: record = .deletedButNotFolder
            case .failed: return .ended(.recordLeft(loginItemLeftOff: loginItemWasOn))
            }
        }
        var leftovers = await parts.deleteCaches()
        if await !parts.deleteSettings() {
            leftovers.insert(.settings)
        }
        guard app.canMove else {
            return .ended(.finished(app: .stays, record: record, leftovers: leftovers))
        }
        // Both texts are made while the app is still there to look words up in.
        let moved = UninstallEnding.finished(app: .inTrash, record: record, leftovers: leftovers)
        let notMoved = UninstallEnding.finished(app: .couldNotMove, record: record, leftovers: leftovers)
        let ifMoved = UninstallNotice(moved)
        let ifNotMoved = UninstallNotice(notMoved)
        parts.prepareLastWindow(moved: ifMoved, notMoved: ifNotMoved)
        return await parts.moveAppToTrash() ? .ended(moved, ifMoved) : .ended(notMoved, ifNotMoved)
    }

    private static func reasonNotToStart(_ parts: any UninstallParts, keepsRecord: Bool) -> UninstallEnding? {
        if parts.updateStage() == .beingInstalled {
            return .updateUnderWay
        }
        if parts.isAnotherCopyOpen() {
            return .anotherCopyOpen
        }
        guard !keepsRecord else { return nil }
        if let link = parts.recordLink() {
            return .recordIsLinked(link)
        }
        return parts.isRecordWithinReach() ? nil : .recordOutOfReach
    }

    /// What keeps a stopped Sight from removing anything: an ending still to be told whether opening at login stays
    /// off. The other copy comes before what is owed, since its words lead to a start that clears that too.
    private static func reasonNotToRemove(
        _ parts: any UninstallParts, after stop: UninstallStop, keepsRecord: Bool
    ) -> ((Bool) -> UninstallEnding)? {
        if stop == .notStopped {
            return UninstallEnding.didNotStop
        }
        if parts.isAnotherCopyOpen() {
            return UninstallEnding.anotherCopyOpened
        }
        guard keepsRecord, stop == .stoppedStillOwing else { return nil }
        return UninstallEnding.deletionStillOwed
    }
}
