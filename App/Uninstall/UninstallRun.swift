// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
import SightStore
import Synchronization

struct UninstallActions {
    let bundle: UninstallBundle
    let files: UninstallFiles
    let login: UninstallLogin
    let updates: UninstallUpdates
    let pending: @MainActor () -> Task<Void, Never>?
    let close: @MainActor () -> Void
    let stopVitals: @MainActor (Duration) async -> Bool
    let deleteSettings: @MainActor (UninstallFiles) -> Bool
    let prepare: @MainActor (UninstallNotice, UninstallNotice) -> Void
}

/// One attempt uses the recording owner's own place. No probe ever opens another copy.
@MainActor
final class UninstallRun: UninstallParts {
    private let owner: LiveWiring<RealParts>
    private let actions: UninstallActions
    private weak var copy: OpenCopy?
    private let url: URL?
    private var stopping = false
    private var mayDelete = false
    private(set) var linkURL: URL?

    init(_ owner: LiveWiring<RealParts>, actions: UninstallActions) async {
        self.owner = owner
        self.actions = actions
        let place = await owner.started.place
        copy = place?.copy
        url = place?.url
    }

    func isAnotherCopyOpen() -> Bool {
        guard let copy, let url, copy.stillHoldsPlace(beside: url) else { return true }
        return copy.isAnotherOpen
    }

    func recordLink() -> UninstallRecordLink? {
        let link = url.flatMap { StoreFiles(of: $0).linkForFinder() }
        linkURL = link?.url
        return link.map { $0.kind == .folder ? .folder : .file }
    }

    func isRecordWithinReach() -> Bool {
        url.map { StoreFiles(of: $0).isWithinReach() } ?? false
    }

    func updateStage() -> UninstallUpdateStage {
        actions.updates.updateStage()
    }

    func app() async -> UninstallApp {
        await actions.bundle.app()
    }

    func stopUpdates(within limit: Duration) async -> Bool {
        guard await actions.updates.stopUpdates(within: limit), !Task.isCancelled else { return false }
        guard let pending = actions.pending() else { return true }
        return await owner.parts.value(of: pending, until: nil) != nil
    }

    func resumeUpdates() {
        if !stopping {
            actions.updates.resumeUpdates()
        }
    }

    func turnOffLoginItem() async -> UninstallLoginItem {
        await actions.login.turnOff()
    }

    func turnOnLoginItem() async -> Bool {
        await actions.login.turnOn()
    }

    func isEarlierDeletionOwed() async -> Observed<Bool> {
        await Self.owed(owner, finish: false)
    }

    func finishEarlierDeletion() async -> Bool {
        await Self.owed(owner, finish: true) == .known(false)
    }

    private static func current(_ live: isolated LiveWiring<RealParts>) -> Bool {
        guard live.standing == .recording, let store = live.started.store else { return false }
        return !live.changes.isOwed && !live.changes.defaultUnknown && !live.checking
            && live.edit == nil && live.deletion == nil && store.flows.hold == nil
            && store.state.withLock { $0.pending == nil && !$0.stopped }
    }

    private static func owed(_ live: isolated LiveWiring<RealParts>, finish: Bool) async -> Observed<Bool> {
        if live.started.store == nil, live.standing == .starting, let opening = live.steps {
            guard await live.parts.value(of: opening, until: nil) != nil else { return .known(true) }
        }
        while let deletion = live.deletion {
            guard await live.parts.value(of: deletion, until: nil) != nil else { return .known(true) }
        }
        guard let store = live.started.store else {
            return live.standing == .storeNotOpen ? .unknown(.notReported) : .known(true)
        }
        guard current(live), !Task.isCancelled else { return .known(true) }
        let number = live.changes.known
        if finish {
            // Chain this work with the list writes that both erase and stop already join, even after Cancel.
            let work = Task { await store.flows.finishClearing() }
            let previous = live.noting
            live.noting = Task {
                await previous?.value
                _ = await work.value
            }
            guard await live.parts.value(of: work, until: nil) == true else { return .known(true) }
        }
        let debt = await store.flows.isClearingOwed()
        return .known(debt || !current(live) || live.changes.known != number || !store.flows.givesFarEnds)
    }

    func stopEverything(keepsRecord: Bool, within limit: Duration) async -> UninstallStop {
        guard !stopping else { return .notStopped }
        stopping = true
        let clock = owner.parts
        let end = clock.elapsed() + min(limit, Uninstaller.stopLimit)
        actions.close()
        let vitals = Task { await actions.stopVitals(max(.zero, end - clock.elapsed())) }
        let stop = Task { await Self.end(owner, keeping: keepsRecord, by: end) }
        guard let result = await clock.value(of: stop, until: end), result != .notStopped,
              await clock.value(of: vitals, until: end) == true, clock.elapsed() < end, !Task.isCancelled
        else { return .notStopped }
        mayDelete = !keepsRecord
        return result
    }

    private static func end(_ live: isolated LiveWiring<RealParts>, keeping: Bool, by end: Duration) async
        -> UninstallStop
    {
        guard live.standing != .over else { return .notStopped }
        let store = live.started.store
        if keeping, current(live) {
            store?.state.withLock { $0.keptClear = false }
        }
        let why: LiveStop = keeping ? .uninstallKeepingRecord : .uninstallDeletingRecord
        guard case .ended = await live.stop(why, by: end) else { return .notStopped }
        if keeping, store?.state.withLock({ $0.keptClear }) != true {
            return .stoppedStillOwing
        }
        return .stopped
    }

    func deleteRecord() async -> UninstallRecordDeletion {
        guard mayDelete, let url, !isAnotherCopyOpen() else { return .failed }
        mayDelete = false
        switch await StoreFiles(of: url).delete() {
        case .deleted: return .deleted
        case .deletedButNotFolder: return .deletedButNotFolder
        case .linked, .failed: return .failed
        }
    }

    func deleteCaches() async -> Set<UninstallLeftover> {
        await actions.files.deleteCaches()
    }

    func deleteSettings() async -> Bool {
        actions.deleteSettings(actions.files)
    }

    func prepareLastWindow(moved: UninstallNotice, notMoved: UninstallNotice) {
        actions.prepare(moved, notMoved)
    }

    func moveAppToTrash() async -> Bool {
        await actions.bundle.moveAppToTrash()
    }
}
