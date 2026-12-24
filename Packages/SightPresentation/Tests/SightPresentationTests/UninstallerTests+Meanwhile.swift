// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// What changes on the Mac while an uninstall is under way: something more that is owed to the record, a second copy
/// of Sight that opens, and a person who cancels. And how fresh each look is when it decides.
extension UninstallerTests {
    typealias Look = ScriptedUninstall.Look
    typealias Call = ScriptedUninstall.Call

    /// Nothing is gone, and opening at login is as it was.
    static func isWhole(_ mac: Mac) -> Bool {
        !mac.isMissingSomething && mac.opensAtLogin
    }

    // MARK: - A deletion that comes to be owed

    /// When it comes to be owed, after the look at what is owed.
    enum OwedLater: Sendable, CaseIterable {
        case afterFinishing, asTheLoginItemGoes, asSightStops
    }

    @Test(arguments: OwedLater.allCases)
    func `a kept record never holds what is still to be deleted once the app is gone`(owed: OwedLater) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(owed == .afterFinishing)))
        // Turning the login item off is the first step after the finishing.
        let step: Step = owed == .asSightStops ? .stopEverything : .turnOffLoginItem
        parts.during = {
            if $0 == step {
                parts.change { $0.owesDeletion = .known(true) }
            }
        }
        let uninstaller = await Self.run(parts, .keepData)
        #expect(parts.steps.contains(.finishEarlierDeletion) == (owed == .afterFinishing))
        #expect(parts.steps.suffix(3) == [.turnOffLoginItem, .stopEverything, .turnOnLoginItem])
        #expect(Self.ending(uninstaller) == .deletionStillOwed(loginItemLeftOff: false))
        #expect(Self.isWhole(parts.mac))
        #expect(!uninstaller.allowsWindows)
    }

    @Test func `what a deleted record still owed as Sight stopped does not matter`() async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .deleted, leftovers: []))
    }

    @Test(arguments: [Answer.deleteData, .keepData])
    func `the stop is told whether the record is kept`(answer: Answer) async {
        let parts = ScriptedUninstall()
        _ = await Self.run(parts, answer)
        #expect(parts.stopKeptRecord == (answer == .keepData))
    }

    // MARK: - A second copy that opens

    /// A step during which the second copy opens, and how the uninstall then ends.
    struct SecondCopy: Sendable {
        let opens: Step
        let answer: Answer
        let ending: UninstallEnding
    }

    @Test(arguments: [
        SecondCopy(opens: .stopUpdates, answer: .deleteData, ending: .anotherCopyOpen),
        SecondCopy(opens: .stopUpdates, answer: .keepData, ending: .anotherCopyOpen),
        SecondCopy(opens: .finishEarlierDeletion, answer: .keepData, ending: .anotherCopyOpen),
        SecondCopy(
            opens: .turnOffLoginItem, answer: .deleteData, ending: .anotherCopyOpened(loginItemLeftOff: false)
        ),
        SecondCopy(opens: .turnOffLoginItem, answer: .keepData, ending: .anotherCopyOpened(loginItemLeftOff: false)),
        SecondCopy(opens: .stopEverything, answer: .deleteData, ending: .anotherCopyOpened(loginItemLeftOff: false)),
        SecondCopy(opens: .stopEverything, answer: .keepData, ending: .anotherCopyOpened(loginItemLeftOff: false)),
    ])
    func `a second copy that opens before anything is removed stops it`(copy: SecondCopy) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        parts.during = {
            if $0 == copy.opens {
                parts.hasAnotherCopy = true
            }
        }
        let uninstaller = await Self.run(parts, copy.answer)
        #expect(parts.steps.contains(copy.opens))
        #expect(Self.ending(uninstaller) == copy.ending)
        #expect(Self.isWhole(parts.mac))
        // Where Sight goes on it goes on as before, and where it has stopped it only quits.
        #expect(parts.mac.isRunning == !copy.ending.hasStopped)
        #expect(parts.mac.checksForUpdates == !copy.ending.hasStopped)
    }

    /// Its words lead to a start that clears what is owed too, and the other way round they would not.
    @Test func `a second copy is said before what is owed`() async {
        let parts = ScriptedUninstall()
        parts.during = {
            if $0 == .stopEverything {
                parts.hasAnotherCopy = true
                parts.change { $0.owesDeletion = .known(true) }
            }
        }
        #expect(await Self.ending(Self.run(parts, .keepData)) == .anotherCopyOpened(loginItemLeftOff: false))
    }

    // MARK: - How fresh a look is

    @Test func `what the person deletes while an update is cancelled is cleared too`() async {
        let parts = ScriptedUninstall(Mac(update: .canBeCancelled))
        parts.during = {
            if $0 == .stopUpdates {
                parts.change { $0.owesDeletion = .known(true) }
            }
        }
        let uninstaller = await Self.run(parts, .keepData)
        #expect(parts.steps.contains(.finishEarlierDeletion))
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .kept, leftovers: []))
    }

    /// What may have changed is looked at after each wait, right before what relies on it.
    @Test func `every look comes right before what relies on it`() async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        _ = await Self.run(parts, .keepData)
        let mayStart: [Call] = [.look(.updateStage), .look(.anotherCopy)]
        let question = mayStart + [.look(.app)]
        // The stage once more, to say what is waited for.
        let updates = mayStart + [.look(.updateStage), .step(.stopUpdates)]
        let owed: [Call] = [.look(.owedDeletion), .step(.finishEarlierDeletion)]
        let stop = mayStart + [.step(.turnOffLoginItem), .step(.stopEverything)]
        let removal: [Call] = [
            .look(.anotherCopy), .step(.deleteCaches), .step(.deleteSettings), .step(.prepareLastWindow),
            .step(.moveAppToTrash),
        ]
        #expect(parts.calls == question + updates + owed + stop + removal)
    }

    // MARK: - A person who cancels

    /// Whatever the look then answers, Cancel holds.
    @Test(arguments: [Observed<Bool>.known(false), .known(true), .unknown(.notReported)])
    func `cancelling while Sight looks at what is owed removes nothing`(owed: Observed<Bool>) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: owed))
        let uninstaller = Uninstaller(parts: parts)
        parts.duringLook = {
            if $0 == .owedDeletion {
                uninstaller.cancel()
            }
        }
        await Self.run(uninstaller, .keepData)
        #expect(uninstaller.state == .idle)
        #expect(parts.steps == [.stopUpdates, .resumeUpdates])
        #expect(Self.isWhole(parts.mac) && parts.mac.isRunning)
    }

    /// The store refuses work in a cancelled task, so a late Cancel must not reach the parts at all.
    @Test(arguments: [Answer.deleteData, .keepData])
    func `a Cancel that comes too late reaches no step`(answer: Answer) async {
        let parts = ScriptedUninstall()
        let uninstaller = Uninstaller(parts: parts)
        parts.during = {
            if $0 != .stopUpdates {
                uninstaller.cancel()
            }
        }
        await Self.run(uninstaller, answer)
        #expect(parts.steps.last == .moveAppToTrash)
        #expect(parts.callsWhileCancelled.isEmpty)
    }
}
