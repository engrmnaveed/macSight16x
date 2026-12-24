// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation

/// A made-up Mac with Sight on it, for the tests of uninstalling: it does what each part says it does, keeps how things
/// stood after every step, and fails the steps it is told to. It touches no file, no Trash and no setting.
@MainActor
final class ScriptedUninstall: UninstallParts {
    /// What an uninstall does, a case a call. Looking is not among them.
    enum Step: Sendable, Hashable, CaseIterable {
        case stopUpdates, finishEarlierDeletion, turnOffLoginItem, stopEverything
        case deleteRecord, deleteCaches, deleteSettings, prepareLastWindow, moveAppToTrash
        case resumeUpdates, turnOnLoginItem
    }

    /// How things stand on the made-up Mac.
    struct Mac: Sendable, Equatable {
        var appIsInPlace = true
        var recordIsWhole = true
        var hasSettings = true
        var caches: Set<UninstallLeftover> = [.caches, .webStorage, .cookies, .windowState]
        var opensAtLogin = true
        var checksForUpdates = true
        var update = UninstallUpdateStage.nothing
        var owesDeletion = Observed<Bool>.known(false)
        /// Whether Sight reads and writes: its windows, its readers and its store.
        var isRunning = true

        /// Whether anything of Sight is gone.
        var isMissingSomething: Bool {
            !appIsInPlace || !recordIsWhole || !hasSettings || caches.count < 4
        }
    }

    private(set) var mac: Mac
    /// The steps in the order they were asked for, each with how things stood after it.
    private(set) var log: [(step: Step, after: Mac)] = []
    private(set) var limits: [Step: Duration] = [:]
    private(set) var lastWindow: [UninstallNotice] = []

    /// Where the app is, as the look finds it.
    var place = UninstallApp.moves
    var hasAnotherCopy = false
    /// Whether the record's folder holds a file of the person's own.
    var folderHoldsOthers = false
    var failing: Set<Step> = []
    /// Called as a step begins, before it changes anything.
    var during: (Step) -> Void = { _ in }

    init(_ mac: Mac = Mac()) {
        self.mac = mac
    }

    var steps: [Step] {
        log.map(\.step)
    }

    /// Does a step unless it is to fail, and says whether it did.
    @discardableResult
    private func take(_ step: Step, _ change: (inout Mac) -> Void) -> Bool {
        during(step)
        let works = !failing.contains(step)
        if works {
            change(&mac)
        }
        log.append((step, mac))
        return works
    }

    // MARK: Looking

    func updateStage() -> UninstallUpdateStage {
        mac.update
    }

    func isAnotherCopyOpen() -> Bool {
        hasAnotherCopy
    }

    func app() async -> UninstallApp {
        place
    }

    func isEarlierDeletionOwed() async -> Observed<Bool> {
        mac.owesDeletion
    }

    /// Something changes on this Mac while the question stands.
    func change(_ change: (inout Mac) -> Void) {
        change(&mac)
    }

    // MARK: Before anything is removed

    func stopUpdates(within limit: Duration) async -> Bool {
        limits[.stopUpdates] = limit
        return take(.stopUpdates) {
            $0.update = .nothing
            $0.checksForUpdates = false
        }
    }

    func resumeUpdates() {
        take(.resumeUpdates) { $0.checksForUpdates = true }
    }

    func finishEarlierDeletion() async -> Bool {
        take(.finishEarlierDeletion) { $0.owesDeletion = .known(false) }
    }

    func turnOffLoginItem() async -> UninstallLoginItem {
        let wasOn = mac.opensAtLogin
        guard take(.turnOffLoginItem, { $0.opensAtLogin = false }) else { return .stillOn }
        return wasOn ? .turnedOff : .wasOff
    }

    func turnOnLoginItem() async -> Bool {
        take(.turnOnLoginItem) { $0.opensAtLogin = true }
    }

    func stopEverything(within limit: Duration) async -> Bool {
        limits[.stopEverything] = limit
        return take(.stopEverything) { $0.isRunning = false }
    }

    // MARK: Removing

    func deleteRecord() async -> UninstallRecordDeletion {
        guard take(.deleteRecord, { $0.recordIsWhole = false }) else { return .failed }
        return folderHoldsOthers ? .deletedButNotFolder : .deleted
    }

    func deleteCaches() async -> Set<UninstallLeftover> {
        during(.deleteCaches)
        // One that fails leaves two of the four, so what is named is not simply all or nothing.
        mac.caches = failing.contains(.deleteCaches) ? [.cookies, .windowState] : []
        log.append((.deleteCaches, mac))
        return mac.caches
    }

    func deleteSettings() async -> Bool {
        take(.deleteSettings) { $0.hasSettings = false }
    }

    func prepareLastWindow(moved: UninstallNotice, notMoved: UninstallNotice) {
        lastWindow = [moved, notMoved]
        take(.prepareLastWindow) { _ in }
    }

    func moveAppToTrash() async -> Bool {
        take(.moveAppToTrash) { $0.appIsInPlace = false }
    }
}
