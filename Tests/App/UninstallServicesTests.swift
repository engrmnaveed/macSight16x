// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
import Testing

@Suite(.timeLimit(.minutes(5)))
@MainActor
struct UninstallServicesTests {
    /// A change can succeed despite an error or have no effect. The only answer is the next reading.
    private actor Service: LoginItemService {
        var status: LoginItemStatus
        let after: LoginItemStatus
        var calls: [String] = []

        init(_ status: LoginItemStatus, after: LoginItemStatus) {
            self.status = status
            self.after = after
        }

        func read() -> LoginItemReading {
            calls.append("read")
            return LoginItemReading(status: status, isInPlaceThatLasts: false)
        }

        func turnOff() {
            calls.append("off")
            status = after
        }

        func turnOn() {
            calls.append("on")
            status = after
        }

        @MainActor func openSystemSettings() {
            Issue.record("No settings window should open")
        }
    }

    @Test(arguments: LoginItemStatus.allCases, LoginItemStatus.allCases)
    func `even a disabled item is removed and only an enabled one is owed back`(
        before: LoginItemStatus, after: LoginItemStatus
    ) async {
        let service = Service(before, after: after)
        let item = UninstallLogin(service: service)
        let expected: UninstallLoginItem = if after == .opensAtLogin {
            .stillOn
        } else {
            before == .opensAtLogin ? .turnedOff : .wasOff
        }
        #expect(await item.turnOff() == expected)
        #expect(await service.calls == ["read", "off", "read"])
    }

    @Test(arguments: LoginItemStatus.allCases)
    func `restoring the item succeeds only when it opens again`(after: LoginItemStatus) async {
        let service = Service(.off, after: after)
        let item = UninstallLogin(service: service)
        #expect(await item.turnOn() == (after == .opensAtLogin))
        #expect(await service.calls == ["on", "read"])
    }

    @Test func `with no updater there is nothing to stop or resume`() async {
        let part = UninstallUpdates(updates: nil)
        #expect(part.updateStage() == .nothing)
        #expect(await part.stopUpdates(within: .zero))
        part.resumeUpdates()
    }

    private let updater = PlayedUpdater()

    private func offer(ready: Bool = false, agreed: Bool = false) throws -> AppUpdates {
        let updates = try AppUpdates.played(by: updater, showWindow: {})
        updates.handle(.launched)
        updates.handle(.pressedUpdate)
        let release = try #require(UpdateRelease(version: "1.1.0", build: "4"))
        let offer = UpdateOffer(release: release, notes: UpdateNotes(ObservedString("Changes")), isReady: ready)
        let now = Date(timeIntervalSinceReferenceDate: 0)
        updater.report(.found(offer, date: now))
        if agreed {
            updates.handle(.showedOffer(date: now.addingTimeInterval(-60)))
            updates.handle(.agreed(mayReplace: true, date: now))
        }
        return updates
    }

    @Test(arguments: [true, false])
    func `a ready offer is abandoned and a plain offer only put off`(ready: Bool) async throws {
        let updates = try offer(ready: ready)
        let part = UninstallUpdates(updates: updates)
        let before = updater.calls
        let answer = updates.model.answer
        part.resumeUpdates()
        #expect(part.updateStage() == (ready ? .canBeCancelled : .nothing))
        #expect(updater.calls == before)
        let stop = Task { await part.stopUpdates(within: .seconds(60)) }
        while updater.calls == before, !Task.isCancelled {
            await Task.yield()
        }
        #expect(updater.calls.last == (ready ? "abandon" : "putOff"))
        updater.report(.ended)
        #expect(await stop.value)
        #expect(updates.model.answer == answer)
        #expect(updates.model.isAutomatic)
        updates.press(.checkNow)
        #expect(updater.calls.last == "stop")
        part.resumeUpdates()
        part.resumeUpdates()
        #expect(updater.calls.suffix(2) == ["stop", "start"])
    }

    @Test func `a download is cancelled and the end is awaited`() async throws {
        let part = try UninstallUpdates(updates: offer(agreed: true))
        #expect(part.updateStage() == .canBeCancelled)
        #expect(await !part.stopUpdates(within: .zero))
        #expect(updater.calls.last == "cancel")
        updater.report(.ended)
        #expect(updater.calls.last == "stop")
    }

    @Test func `unpacking waits up to the limit and a late ready answer never installs`() async throws {
        let part = try UninstallUpdates(updates: offer(agreed: true))
        updater.report(.progressed(.unpacking))
        #expect(part.updateStage() == .canBeCancelled)
        #expect(await !part.stopUpdates(within: .zero))
        updater.report(.ready)
        updater.report(.ended)
        #expect(updater.calls.suffix(2) == ["abandon", "stop"])
        #expect(!updater.calls.contains("installAndReopen"))
    }

    @Test func `cancelling the wait for unpacking returns without waiting for its end`() async throws {
        let updates = try offer(agreed: true)
        updater.report(.progressed(.unpacking))
        let part = UninstallUpdates(updates: updates)
        let stop = Task { await part.stopUpdates(within: .seconds(600)) }
        while !updates.model.isStopped, !Task.isCancelled {
            await Task.yield()
        }
        stop.cancel()
        #expect(await !stop.value)
        part.resumeUpdates()
        updater.report(.ready)
        #expect(updater.calls.last == "installAndReopen")
    }

    @Test func `an installation stays under way`() async throws {
        let part = try UninstallUpdates(updates: offer(agreed: true))
        updater.report(.progressed(.unpacking))
        updater.report(.ready)
        let before = updater.calls
        #expect(part.updateStage() == .beingInstalled)
        #expect(await !part.stopUpdates(within: .zero))
        #expect(updater.calls == before)
    }
}
