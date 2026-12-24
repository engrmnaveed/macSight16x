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
/// **Demo mode** asks the same question and is given no parts, so no answer in it removes anything.
@MainActor
@Observable
public final class Uninstaller {
    /// Where an uninstall is.
    public enum State: Sendable, Equatable {
        /// Nobody is uninstalling.
        case idle
        /// The question is asked.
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
            if let reason = Self.reasonNotToStart(parts) {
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
        if let reason = Self.reasonNotToStart(parts) {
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
        state = .removing
        return switch await parts.turnOffLoginItem() {
        case .turnedOff: .ready(loginItemWasOn: true)
        case .wasOff: .ready(loginItemWasOn: false)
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
        case .unknown: return .stopped(.recordNotOpen)
        case .known(true): break
        }
        state = .preparing(.finishingEarlierDeletion)
        let isFinished = await parts.finishEarlierDeletion()
        guard !Task.isCancelled else { return .cancelled }
        return isFinished ? nil : .stopped(.earlierDeletionUnfinished)
    }

    /// Steps 4 to 8: everything stops, then the record, the caches, the settings and the app go. Gives back how it
    /// ended.
    private func remove(_ parts: any UninstallParts, keepsRecord: Bool, loginItemWasOn: Bool) async -> State {
        guard await parts.stopEverything(within: Self.stopLimit) else {
            let isBack = loginItemWasOn ? await parts.turnOnLoginItem() : true
            return .ended(.didNotStop(loginItemLeftOff: !isBack))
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

    private static func reasonNotToStart(_ parts: any UninstallParts) -> UninstallEnding? {
        if parts.updateStage() == .beingInstalled {
            return .updateUnderWay
        }
        return parts.isAnotherCopyOpen() ? .anotherCopyOpen : nil
    }
}
