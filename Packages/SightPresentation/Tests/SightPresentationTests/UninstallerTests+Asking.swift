// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// What the person does and reads: the question, cancelling, demo mode and the last window.
extension UninstallerTests {
    // MARK: - Cancelling

    @Test(arguments: [Step.stopUpdates, .finishEarlierDeletion], [true, false])
    func `it can be cancelled while nothing is removed yet`(step: Step, stepFails: Bool) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .known(true)))
        parts.failing = stepFails ? [step] : []
        let uninstaller = Uninstaller(parts: parts)
        parts.during = {
            if $0 == step {
                uninstaller.cancel()
            }
        }
        await Self.run(uninstaller, .keepData)
        #expect(uninstaller.state == .idle)
        #expect(parts.steps.suffix(2) == [step, .resumeUpdates])
        #expect(!parts.mac.isMissingSomething && parts.mac.opensAtLogin && parts.mac.isRunning)

        // It can be asked again.
        parts.during = { _ in }
        parts.failing = []
        await Self.run(uninstaller, .deleteData)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .deleted, leftovers: []))
    }

    @Test func `it can't be cancelled later, and no window opens`() async {
        let parts = ScriptedUninstall()
        let uninstaller = Uninstaller(parts: parts)
        var allowed: [Step: Bool] = [:]
        parts.during = {
            allowed[$0] = uninstaller.allowsWindows
            if $0 != .stopUpdates {
                uninstaller.cancel()
            }
        }
        await Self.run(uninstaller, .deleteData)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .deleted, leftovers: []))
        #expect(allowed.filter(\.value).map(\.key) == [.stopUpdates])
        #expect(!uninstaller.allowsWindows)
    }

    // MARK: - The question

    @Test func `the question is about where the app is, and Cancel changes nothing`() async {
        let parts = ScriptedUninstall()
        parts.place = .staysReadOnly
        let uninstaller = Uninstaller(parts: parts)
        uninstaller.ask()
        await uninstaller.task?.value
        #expect(uninstaller.state == .asking(UninstallQuestion(app: .staysReadOnly, isDemo: false)))
        uninstaller.answer(.cancel)
        #expect(uninstaller.state == .idle)
        #expect(uninstaller.task == nil)
        #expect(parts.log.isEmpty && parts.mac == Mac())
    }

    /// The question is not asked, and where the reason comes while it stands, the answer does nothing.
    @Test(arguments: [UninstallEnding.updateUnderWay, .anotherCopyOpen], [true, false])
    func `an update being installed or a second copy keeps it from starting`(
        reason: UninstallEnding, whileAsked: Bool
    ) async {
        let parts = ScriptedUninstall()
        let uninstaller = Uninstaller(parts: parts)
        let happen = {
            if reason == .anotherCopyOpen {
                parts.hasAnotherCopy = true
            } else {
                parts.change { $0.update = .beingInstalled }
            }
        }
        if !whileAsked {
            happen()
        }
        uninstaller.ask()
        await uninstaller.task?.value
        if whileAsked {
            happen()
        }
        uninstaller.answer(.deleteData)
        await uninstaller.task?.value
        #expect(Self.ending(uninstaller) == reason)
        #expect(!parts.steps.contains(.stopUpdates))
        #expect(!parts.mac.isMissingSomething && parts.mac.opensAtLogin && parts.mac.isRunning)
        uninstaller.closeNotice()
        #expect(uninstaller.state == .idle)
    }

    @Test func `a second press does nothing`() async {
        let parts = ScriptedUninstall()
        let uninstaller = Uninstaller(parts: parts)
        uninstaller.answer(.deleteData)
        #expect(uninstaller.state == .idle)
        uninstaller.ask()
        uninstaller.ask()
        await uninstaller.task?.value
        uninstaller.answer(.keepData)
        uninstaller.answer(.deleteData)
        uninstaller.ask()
        await uninstaller.task?.value
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(Set(parts.steps).count == parts.steps.count)

        // Sight has stopped: nothing starts again, and the notice stands until it quits.
        let end = uninstaller.state
        uninstaller.closeNotice()
        uninstaller.ask()
        uninstaller.answer(.deleteData)
        #expect(uninstaller.state == end)
        #expect(uninstaller.task == nil)
    }

    @Test func `demo mode asks and removes nothing`() {
        let uninstaller = Uninstaller(parts: nil)
        for answer in [Answer.deleteData, .keepData, .cancel] {
            uninstaller.ask()
            #expect(uninstaller.state == .asking(UninstallQuestion(app: .moves, isDemo: true)))
            uninstaller.answer(answer)
            #expect(uninstaller.task == nil)
        }
        #expect(uninstaller.state == .idle)
    }

    // MARK: - What is said

    @Test func `what takes time is said, and only where it happens`() async {
        for (mac, expected) in [
            (Mac(), [UninstallProgress?.none]),
            (Mac(update: .canBeCancelled), [.cancellingUpdate]),
            (Mac(owesDeletion: .known(true)), [nil, .finishingEarlierDeletion]),
            (Mac(update: .canBeCancelled, owesDeletion: .known(true)), [.cancellingUpdate, .finishingEarlierDeletion]),
        ] {
            let parts = ScriptedUninstall(mac)
            let uninstaller = Uninstaller(parts: parts)
            var said: [UninstallProgress?] = []
            parts.during = { _ in
                if case let .preparing(progress) = uninstaller.state {
                    said.append(progress)
                }
            }
            await Self.run(uninstaller, .keepData)
            #expect(said == expected)
        }
    }

    /// Nothing can be looked up in the app's folder once it has moved.
    @Test(arguments: [true, false])
    func `the last window's words are made before the app moves`(moves: Bool) async {
        let parts = ScriptedUninstall()
        parts.failing = moves ? [.deleteCaches] : [.deleteCaches, .moveAppToTrash]
        let uninstaller = await Self.run(parts, .keepData)
        guard case let .ended(ending, notice) = uninstaller.state else {
            Issue.record("it did not end")
            return
        }
        #expect(parts.steps.suffix(2) == [.prepareLastWindow, .moveAppToTrash])
        #expect(parts.lastWindow.count == 2)
        #expect(notice == parts.lastWindow[moves ? 0 : 1])
        #expect(notice == UninstallNotice(ending))
        #expect(parts.lastWindow[0] != parts.lastWindow[1])
    }

    /// The folder that a notice names is the one the store is opened in.
    @Test func `the record's folder in the words is the store's own`() {
        let home = URL(filePath: "/home of a person/", directoryHint: .isDirectory)
        let support = home.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let folder = VitalsWiring.storeLocation(inApplicationSupport: support).deletingLastPathComponent()
        #expect(folder == home.appending(path: UninstallNotice.recordFolder, directoryHint: .isDirectory))
    }
}
