// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SightExplain
import SightPresentation
import SightStore
import SightUI
import SwiftUI
import Synchronization

struct UninstallActions {
    let bundle: UninstallBundle
    let files: UninstallFiles
    let login: UninstallLogin
    let updates: UninstallUpdates
    let pending: @MainActor () -> Task<Void, Never>?
    let storage: ClosingSettings
    let stopMeter: @MainActor () -> Void
    let closeWindows: @MainActor () -> Void
    let removeItem: @MainActor () -> Void
    let stopVitals: @MainActor (Duration) async -> Bool
    let writersIdle: @MainActor () -> Bool
    let synchronize: @MainActor (String) -> Bool
    let removeDomain: @MainActor (String) -> Void
    let isEmpty: @MainActor (String) -> Bool
    let noticeAction: @MainActor (UninstallPress) -> Void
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
    var visibleFrame: @MainActor (NSWindow) -> CGRect? = { ($0.screen ?? .main)?.visibleFrame }
    private(set) var linkURL: URL?
    private(set) var windows: (moved: SightWindow, notMoved: SightWindow)?

    init(_ owner: LiveWiring<RealParts>, actions: UninstallActions) async {
        self.owner = owner
        self.actions = actions
        let place = await owner.started.place
        copy = place?.copy
        url = place?.url ?? (try? owner.parts.location())
    }

    func isAnotherCopyOpen() -> Bool {
        guard let copy else { return stopping || (recordLink() == nil && isRecordWithinReach()) }
        guard let url, copy.stillHoldsPlace(beside: url) else { return true }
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

    /// The initial task ends before the runs open. Neither that opening nor a routine check has a task to join.
    private static func settled(_ live: isolated LiveWiring<RealParts>, by end: Duration? = nil) async -> Bool {
        let before = live.changes.known
        while live.standing == .starting || live.standing == .opening || live.checking {
            let now = live.parts.elapsed()
            let next = now + .milliseconds(50)
            let wake = min(next, end ?? next)
            guard live.standing != .over, now < wake else { return false }
            do {
                try await live.parts.sleep(until: wake)
            } catch {
                return false
            }
        }
        // A check can have started a change of the list before handing back the actor.
        if live.changes.known != before, let turn = live.latestTurn {
            guard await live.parts.value(of: turn, until: end) != nil else { return false }
        }
        return !Task.isCancelled
    }

    private static func owed(_ live: isolated LiveWiring<RealParts>, finish: Bool) async -> Observed<Bool> {
        guard await settled(live) else { return .known(true) }
        while let deletion = live.deletion {
            guard await live.parts.value(of: deletion, until: nil) != nil else { return .known(true) }
        }
        guard let store = live.started.store else {
            return live.standing == .storeNotOpen ? .unknown(.notReported) : .known(true)
        }
        if !finish, live.standing == .recording {
            // A new default since the last minute can still have addresses in the record.
            let look = Task { await live.checkDefaultBrowser() }
            guard await live.parts.value(of: look, until: nil) != nil else { return .known(true) }
        }
        guard await settled(live), current(live) else { return .known(true) }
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
        guard await settled(live) else { return .known(true) }
        return .known(debt || !current(live) || live.changes.known != number || !store.flows.givesFarEnds)
    }

    func stopEverything(keepsRecord: Bool, within limit: Duration) async -> UninstallStop {
        guard !stopping else { return .notStopped }
        stopping = true
        let clock = owner.parts
        let end = clock.elapsed() + min(limit, Uninstaller.stopLimit)
        actions.storage.close()
        actions.stopMeter()
        actions.closeWindows()
        actions.removeItem()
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
        let ready = keeping ? await settled(live, by: end) : false
        guard live.standing != .over else { return .notStopped }
        let store = live.started.store
        if ready, current(live) {
            store?.state.withLock { $0.keptClear = false }
        }
        let why: LiveStop = keeping ? .uninstallKeepingRecord : .uninstallDeletingRecord
        guard case .ended = await live.stop(why, by: end) else { return .notStopped }
        return keeping && store?.state.withLock(\.keptClear) != true ? .stoppedStillOwing : .stopped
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
        guard actions.storage.canRemove, actions.writersIdle() else { return false }
        return actions.files.deleteSettings(
            synchronize: actions.synchronize, removeDomain: actions.removeDomain, isEmpty: actions.isEmpty
        )
    }

    func prepareLastWindow(moved: UninstallNotice, notMoved: UninstallNotice) {
        func make(_ notice: UninstallNotice) -> SightWindow {
            let page = UninstallPage<UninstallPress>(notice)
            let host = NSHostingController(rootView: UninstallContentView(page, press: actions.noticeAction))
            let window = SightWindow(
                contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true
            )
            window.title = notice.title
            window.contentViewController = host
            let height = window.contentRect(forFrameRect: visibleFrame(window) ?? .infinite).height
            window.setContentSize(host.sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: height)))
            host.view.layoutSubtreeIfNeeded()
            return window
        }
        windows = (make(moved), make(notMoved))
    }

    func moveAppToTrash() async -> Bool {
        await actions.bundle.moveAppToTrash()
    }
}
