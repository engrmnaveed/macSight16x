// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// A record that lies behind a link: Sight does not delete it, says so while nothing is touched, and goes on running.
extension UninstallerTests {
    @Test(arguments: UninstallRecordLink.allCases)
    func `a record behind a link is said before anything is touched`(link: UninstallRecordLink) async {
        let before = Mac(update: .canBeCancelled, owesDeletion: .known(true))
        let parts = ScriptedUninstall(before)
        parts.link = link
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .recordIsLinked(link))
        // Not even the update is cancelled. Letting one go on that was never stopped does nothing.
        #expect(parts.steps == [.resumeUpdates])
        #expect(parts.mac == before)
        #expect(uninstaller.allowsWindows)
        uninstaller.closeNotice()
        #expect(uninstaller.state == .idle)
    }

    /// It is what the notice tells the person to choose.
    @Test(arguments: UninstallRecordLink.allCases)
    func `a record behind a link can be kept`(link: UninstallRecordLink) async {
        let parts = ScriptedUninstall()
        parts.link = link
        let uninstaller = await Self.run(parts, .keepData)
        #expect(Self.ending(uninstaller) == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(!parts.calls.contains(.look(.recordLink)))
        #expect(parts.mac.recordIsWhole)
    }

    /// As with the disk that it is on away. The words for a link say to keep it, so these can't say to delete it.
    @Test(arguments: UninstallRecordLink.allCases)
    func `a record behind a link that did not open is not kept, and why is said`(link: UninstallRecordLink) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .unknown(.notReported)))
        parts.link = link
        let uninstaller = await Self.run(parts, .keepData)
        #expect(Self.ending(uninstaller) == .linkedRecordNotOpen(link))
        #expect(parts.steps == [.stopUpdates, .resumeUpdates])
        #expect(!parts.mac.isMissingSomething && parts.mac.opensAtLogin && parts.mac.isRunning)
        #expect(uninstaller.allowsWindows)
        uninstaller.closeNotice()
        #expect(uninstaller.state == .idle)
    }

    /// What the notice says to do where the link leads to nothing any more. The store is still not open then: Sight has
    /// not been opened again.
    @Test(arguments: UninstallRecordLink.allCases)
    func `once the person has deleted the link, the uninstall goes on`(link: UninstallRecordLink) async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .unknown(.notReported)))
        parts.link = link
        #expect(await Self.ending(Self.run(parts, .keepData)) == .linkedRecordNotOpen(link))

        parts.link = nil
        // Now the words are those for a record that did not open, and both of the ways that they name are open.
        #expect(await Self.ending(Self.run(parts, .keepData)) == .recordNotOpen)
        #expect(await Self.ending(Self.run(parts, .deleteData))
            == .finished(app: .inTrash, record: .deleted, leftovers: []))
    }

    /// As with a whole Library on a disk that is away: no link of Sight's own is there to be seen. Deleting can't work
    /// then, so the words for a record that did not open, which offer it, are not shown.
    @Test func `a record that is out of reach is not kept, and nothing offers to delete it`() async {
        let parts = ScriptedUninstall(Mac(owesDeletion: .unknown(.notReported)))
        parts.isWithinReach = false
        let uninstaller = await Self.run(parts, .keepData)
        #expect(Self.ending(uninstaller) == .recordOutOfReach)
        #expect(parts.steps == [.stopUpdates, .resumeUpdates])
        #expect(!parts.mac.isMissingSomething && parts.mac.opensAtLogin && parts.mac.isRunning)
        #expect(uninstaller.allowsWindows)
        uninstaller.closeNotice()
        #expect(uninstaller.state == .idle)

        // The disk is back and Sight has not been opened again. Now deleting can work, and the words may offer it.
        parts.isWithinReach = true
        #expect(await Self.ending(Self.run(parts, .keepData)) == .recordNotOpen)
    }

    /// Sight would otherwise stop first, and only then find that nothing can be deleted.
    @Test func `with the data to be deleted, a record that is out of reach is said before anything is touched`() async {
        let before = Mac(update: .canBeCancelled)
        let parts = ScriptedUninstall(before)
        parts.isWithinReach = false
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .recordOutOfReach)
        #expect(parts.steps == [.resumeUpdates])
        #expect(parts.mac == before)
        #expect(uninstaller.allowsWindows)
        uninstaller.closeNotice()
        #expect(uninstaller.state == .idle)

        parts.isWithinReach = true
        #expect(await Self.ending(Self.run(parts, .deleteData))
            == .finished(app: .inTrash, record: .deleted, leftovers: []))
    }

    @Test func `a disk that goes away during a wait is missed before Sight begins to go`() async {
        let parts = ScriptedUninstall(Mac(update: .canBeCancelled))
        parts.during = {
            if $0 == .stopUpdates {
                parts.isWithinReach = false
            }
        }
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .recordOutOfReach)
        #expect(parts.steps == [.stopUpdates, .resumeUpdates])
        #expect(Self.isWhole(parts.mac) && parts.mac.isRunning)
    }

    /// A record that did open needs no look: keeping it touches nothing of it.
    @Test func `a record that is kept is asked for its reach only where it did not open`() async {
        let parts = ScriptedUninstall()
        #expect(await Self.ending(Self.run(parts, .keepData))
            == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(!parts.calls.contains(.look(.recordReach)))
    }

    @Test func `a link that is made during a wait is seen before Sight begins to go`() async {
        let parts = ScriptedUninstall(Mac(update: .canBeCancelled))
        parts.during = {
            if $0 == .stopUpdates {
                parts.link = .folder
            }
        }
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .recordIsLinked(.folder))
        #expect(parts.steps == [.stopUpdates, .resumeUpdates])
        #expect(Self.isWhole(parts.mac) && parts.mac.isRunning)
    }

    /// The deletion looks for it too, so nothing is said to be deleted.
    @Test func `a link that is made after that keeps the record, and the app with it`() async {
        let parts = ScriptedUninstall()
        parts.during = {
            if $0 == .stopEverything {
                parts.link = .folder
            }
        }
        let uninstaller = await Self.run(parts, .deleteData)
        #expect(Self.ending(uninstaller) == .recordLeft(loginItemLeftOff: true))
        #expect(!parts.mac.isMissingSomething)
    }

    @Test func `with the data to be deleted every look comes right before what relies on it`() async {
        let parts = ScriptedUninstall()
        _ = await Self.run(parts, .deleteData)
        let mayStart: [Call] = [.look(.updateStage), .look(.anotherCopy)]
        let mayDelete = mayStart + [.look(.recordLink), .look(.recordReach)]
        let question = mayStart + [.look(.app)]
        // The stage once more, to say what is waited for.
        let updates = mayDelete + [.look(.updateStage), .step(.stopUpdates)]
        let stop = mayDelete + [.step(.turnOffLoginItem), .step(.stopEverything)]
        let removal: [Call] = [
            .look(.anotherCopy), .step(.deleteRecord), .step(.deleteCaches), .step(.deleteSettings),
            .step(.prepareLastWindow), .step(.moveAppToTrash),
        ]
        #expect(parts.calls == question + updates + stop + removal)
    }
}
