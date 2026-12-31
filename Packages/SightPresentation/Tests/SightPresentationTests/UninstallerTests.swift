// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// The steps of uninstalling on a made-up Mac: their order, what a failure of each means, and what is left on the Mac
/// if Sight ends after any of them.
@Suite(.hangCeiling)
@MainActor
struct UninstallerTests {
    typealias Step = ScriptedUninstall.Step
    typealias Mac = ScriptedUninstall.Mac
    typealias Answer = UninstallQuestion.Answer

    /// Asks, answers, and waits for the end.
    static func run(_ parts: ScriptedUninstall, _ answer: Answer) async -> Uninstaller {
        let uninstaller = Uninstaller(parts: parts)
        await run(uninstaller, answer)
        return uninstaller
    }

    static func run(_ uninstaller: Uninstaller, _ answer: Answer) async {
        uninstaller.ask()
        await uninstaller.task?.value
        uninstaller.answer(answer)
        await uninstaller.task?.value
    }

    static func ending(_ uninstaller: Uninstaller) -> UninstallEnding? {
        guard case let .ended(ending, _) = uninstaller.state else { return nil }
        return ending
    }

    // MARK: - The order

    @Test func `with the data deleted the app goes last`() async {
        let parts = ScriptedUninstall()
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(parts.steps == [
            .stopUpdates, .turnOffLoginItem, .stopEverything,
            .deleteRecord, .deleteCaches, .deleteSettings, .prepareLastWindow, .moveAppToTrash,
        ])
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .deleted, leftovers: []))
    }

    @Test func `with the data kept the record is never touched`() async {
        let parts = ScriptedUninstall()
        let uninstaller = await Self.run(parts, .keepData)
        #expect(parts.steps == [
            .stopUpdates, .turnOffLoginItem, .stopEverything,
            .deleteCaches, .deleteSettings, .prepareLastWindow, .moveAppToTrash,
        ])
        #expect(parts.mac.recordIsWhole)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .kept, leftovers: []))
    }

    /// Kept, it could hold what the person deleted, and nobody can tell. Deleted, it does not matter.
    @Test func `a record that did not open is not kept, and can be deleted`() async {
        let kept = ScriptedUninstall(Mac(owesDeletion: .unknown(.notReported)))
        #expect(await Self.ending(Self.run(kept, .keepData)) == .recordNotOpen)
        #expect(kept.steps == [.stopUpdates, .resumeUpdates])
        #expect(!kept.mac.isMissingSomething && kept.mac.opensAtLogin && kept.mac.isRunning)

        let deleted = ScriptedUninstall(Mac(owesDeletion: .unknown(.notReported)))
        #expect(await Self.ending(Self.run(deleted, .deleteData)) == .finished(
            app: .inTrash, record: .deleted, leftovers: []
        ))
    }

    @Test func `a record that is kept is first cleared of what was deleted, while Sight runs`() async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        let uninstaller = await Self.run(parts, .keepData)
        #expect(parts.steps.prefix(4) == [.stopUpdates, .finishEarlierDeletion, .turnOffLoginItem, .stopEverything])
        #expect(parts.log.first { $0.step == .finishEarlierDeletion }?.after.isRunning == true)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .kept, leftovers: []))
    }

    @Test func `a record that is deleted needs no clearing first`() async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        _ = await Self.run(parts, .deleteData)
        #expect(!parts.steps.contains(.finishEarlierDeletion))
    }

    @Test(arguments: UninstallApp.allCases.filter { !$0.canMove }, [Answer.deleteData, .keepData])
    func `an app that can't be moved is never tried, and the rest goes`(place: UninstallApp, answer: Answer) async {
        let parts = ScriptedUninstall()
        parts.place = place
        let uninstaller = await Self.run(parts, answer)
        #expect(!parts.steps.contains(.moveAppToTrash))
        #expect(parts.mac.appIsInPlace)
        #expect(!parts.mac.hasSettings && !parts.mac.opensAtLogin && parts.mac.caches.isEmpty)
        let record: UninstallEnding.Record = answer == .keepData ? .kept : .deleted
        #expect(Self.ending(uninstaller) == .finished(app: .stays, record: record, leftovers: []))
    }

    @Test func `each wait has its limit`() async {
        let parts = ScriptedUninstall()
        _ = await Self.run(parts, .deleteData)
        #expect(parts.limits == [.stopUpdates: .seconds(30), .stopEverything: .seconds(10)])
    }

    // MARK: - Every step fails once

    @Test(arguments: [
        (Step.stopUpdates, UninstallEnding.updateUnderWay),
        (.finishEarlierDeletion, .earlierDeletionUnfinished),
        (.turnOffLoginItem, .loginItemStillOn),
        (.stopEverything, .didNotStop(loginItemLeftOff: false)),
    ])
    func `a failure before anything is removed puts everything back`(step: Step, ending: UninstallEnding) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        parts.failing = [step]
        let uninstaller = await Self.run(parts, .keepData)
        #expect(Self.ending(uninstaller) == ending)
        #expect(!parts.mac.isMissingSomething)
        #expect(parts.mac.opensAtLogin)
        #expect(parts.mac.isRunning)
        // Once it has begun to stop Sight only quits, and the next start checks for updates as ever.
        #expect(parts.mac.checksForUpdates == !ending.hasStopped)
        #expect(uninstaller.allowsWindows == !ending.hasStopped)
    }

    @Test func `an unknown first reading followed by off owes no restoration if the stop fails`() async {
        let parts = ScriptedUninstall()
        parts.firstLoginReadingUnknown = true
        parts.failing = [.stopEverything]
        let result = await Self.run(parts, .keepData)
        #expect(Self.ending(result) == .didNotStop(loginItemLeftOff: false))
        #expect(parts.steps.last == .stopEverything)
        #expect(!parts.steps.contains(.turnOnLoginItem))
        #expect(!parts.mac.isMissingSomething)
    }

    /// What can end an uninstall once Sight has begun to stop, with nothing removed.
    enum Stop: Sendable, CaseIterable {
        case fails, leavesSomethingOwed, letsAnotherCopyOpen

        func ending(loginItemLeftOff: Bool) -> UninstallEnding {
            switch self {
            case .fails: .didNotStop(loginItemLeftOff: loginItemLeftOff)
            case .leavesSomethingOwed: .deletionStillOwed(loginItemLeftOff: loginItemLeftOff)
            case .letsAnotherCopyOpen: .anotherCopyOpened(loginItemLeftOff: loginItemLeftOff)
            }
        }

        @MainActor
        func happen(on parts: ScriptedUninstall) {
            switch self {
            case .fails: parts.failing.insert(.stopEverything)
            case .leavesSomethingOwed: parts.change { $0.owesDeletion = .known(true) }
            case .letsAnotherCopyOpen: parts.hasAnotherCopy = true
            }
        }
    }

    @Test(arguments: Stop.allCases)
    func `opening at login is put back only where it was on, and it is said when that fails`(stop: Stop) async {
        let wasOff = ScriptedUninstall(Mac(opensAtLogin: false))
        wasOff.during = {
            if $0 == .stopEverything {
                stop.happen(on: wasOff)
            }
        }
        #expect(await Self.ending(Self.run(wasOff, .keepData)) == stop.ending(loginItemLeftOff: false))
        #expect(!wasOff.steps.contains(.turnOnLoginItem))

        let fails = ScriptedUninstall()
        fails.failing = [.turnOnLoginItem]
        fails.during = {
            if $0 == .stopEverything {
                stop.happen(on: fails)
            }
        }
        #expect(await Self.ending(Self.run(fails, .keepData)) == stop.ending(loginItemLeftOff: true))
        #expect(!fails.mac.isMissingSomething)
    }

    @Test(arguments: [true, false])
    func `a record that can't be deleted keeps the app and its settings`(opensAtLogin: Bool) async {
        let parts = ScriptedUninstall(Mac(opensAtLogin: opensAtLogin))
        parts.failing = [.deleteRecord]
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(parts.steps.last == .deleteRecord)
        #expect(parts.mac.appIsInPlace && parts.mac.hasSettings)
        #expect(Self.ending(uninstaller) == .recordLeft(loginItemLeftOff: opensAtLogin))
    }

    /// Steps that fail after the record is gone, and what the end then says.
    struct LateFailure: Sendable {
        let failing: Set<Step>
        let app: UninstallEnding.App
        let leftovers: Set<UninstallLeftover>
    }

    @Test(arguments: [
        LateFailure(failing: [.deleteCaches], app: .inTrash, leftovers: [.cookies, .windowState]),
        LateFailure(failing: [.deleteSettings], app: .inTrash, leftovers: [.settings]),
        LateFailure(failing: [.moveAppToTrash], app: .couldNotMove, leftovers: []),
        LateFailure(
            failing: [.deleteCaches, .deleteSettings, .moveAppToTrash],
            app: .couldNotMove,
            leftovers: [.cookies, .windowState, .settings]
        ),
    ])
    func `a failure after the record is gone goes on and is named`(failure: LateFailure) async {
        let parts = ScriptedUninstall()
        parts.failing = failure.failing
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(parts.steps.last == .moveAppToTrash)
        #expect(Self.ending(uninstaller) == .finished(
            app: failure.app, record: .deleted, leftovers: failure.leftovers
        ))
    }

    @Test func `a folder that holds the person's own files is said to stay`() async {
        let parts = ScriptedUninstall()
        parts.folderHoldsOthers = true
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .deletedButNotFolder, leftovers: []))
    }

    // MARK: - Ending after any step

    /// A quit, a log-out or a crash after a step leaves the Mac as it stood then. It holds for every step, whichever
    /// one step fails: either Sight is there and works, or nothing is left that looks like it or brings it back.
    @Test(arguments: [Answer.deleteData, .keepData], [nil] + Step.allCases.map(Optional.some))
    func `whatever interrupts it, Sight works or is gone`(answer: Answer, failing: Step?) async {
        let parts = ScriptedUninstall(Mac(update: .canBeCancelled, owesDeletion: .known(true)))
        parts.failing = failing.map { [$0] } ?? []
        _ = await Self.run(parts, answer)
        #expect(!parts.log.isEmpty)
        for (step, mac) in parts.log {
            if mac.isMissingSomething {
                #expect(!mac.isRunning, "\(step): something was removed while Sight could still write")
                #expect(!mac.opensAtLogin, "\(step): something was removed while Sight still opened at login")
                #expect(mac.update == .nothing, "\(step): something was removed while an update could bring Sight back")
            }
            if !mac.hasSettings || mac.caches.count < 4 {
                #expect(mac.recordIsWhole == (answer == .keepData), "\(step): the settings went before the record")
            }
            if !mac.appIsInPlace {
                #expect(mac.recordIsWhole == (answer == .keepData), "\(step): the app went before the record")
                #expect(mac.hasSettings == (failing == .deleteSettings), "\(step): the app went before the settings")
                #expect(mac.caches.isEmpty == (failing != .deleteCaches), "\(step): the app went before the caches")
                #expect(mac.owesDeletion == .known(false) || answer == .deleteData, "\(step): a kept record owes")
            }
        }
    }
}
