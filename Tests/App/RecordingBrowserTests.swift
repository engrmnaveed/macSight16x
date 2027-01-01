// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightSampling
import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingBrowserTests {
    @Test func `adding a browser holds writing before the row can be saved`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let store = try #require(await owner.started.store)
        var addition: Task<BrowserEdit, Never>?
        try await rig.whileWriterIsBusy {
            addition = Task { await owner.addBrowser(RecordingApps.app()) }
            try await rig.wait { await owner.edit != nil }
            #expect(!store.flows.givesFarEnds)
            #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        }
        #expect(await addition?.value == .applied)
        #expect(store.flows.givesFarEnds)
        _ = await owner.stop(.quit)
    }

    @Test func `start minute wake and an explicit question find a new default and no write asks`() async throws {
        let rig = try RecordingRig()
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("First")) }
        let owner = try await rig.running()
        try #require(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'First'") == 1)
        let checks = rig.apps.answers.withLock { $0.checked.count }
        // This app wasn't a known browser. A new default can have connected before the next question.
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app()) }
        try await rig.record(1, by: owner, count: 1)
        await owner.glanceOpens()
        await owner.glanceOpens()
        #expect(rig.apps.answers.withLock { $0.checked.count } == checks)
        #expect(try rig.places().flows == 1)
        await owner.pullEnded()
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Reader'") == 1)
        #expect(try rig.places() == .none)
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("Third")) }
        await owner.woke()
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Third'") == 1)
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("Fourth")) }
        await owner.checkDefaultBrowser()
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE ground = 1") == 4)
        #expect(rig.apps.answers.withLock { $0.checked.count } == checks + 3)
        try await rig.record(2, by: owner, count: 2)
        #expect(try rig.places() == .none)
        #expect(await owner.stop(.quit) == .ended(isRebuildOwed: false))
    }

    @Test func `a signature check that ran out of time costs another reading at the next minute`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let browser = RecordingApps.app()
        let limited = InstalledApp(uncheckedAt: browser.place, name: browser.name)
        rig.apps.answers.withLock { $0.named = .app(limited) }
        await owner.woke()
        let before = rig.apps.answers.withLock { $0.copies }
        await owner.glanceOpens()
        #expect(rig.apps.answers.withLock { $0.copies } == before)
        await owner.pullEnded()
        #expect(rig.apps.answers.withLock { $0.copies } > before)
        rig.apps.answers.withLock { $0.named = .app(browser) }
        await owner.pullEnded()
        let after = rig.apps.answers.withLock { $0.copies }
        await owner.pullEnded()
        #expect(rig.apps.answers.withLock { $0.copies } == after)
        _ = await owner.stop(.quit)
    }

    @Test func `a default looked up before a newer change saves nothing`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock {
            $0.wait = blocked
            $0.named = .app(RecordingApps.app("Earlier"))
        }
        let first = Task { await owner.listsChanged() }
        try await blocked.reached()
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("Later")) }
        let last = Task { await owner.listsChanged() }
        try await rig.wait { await owner.turnsUnderWay == 2 }
        blocked.release()
        _ = await first.value
        #expect(await last.value)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Earlier'") == 0)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Later'") == 1)
        #expect(await owner.started.store?.flows.givesFarEnds == true)
        _ = await owner.stop(.quit)
    }

    @Test func `taking a browser off waits for the newest clearing even when the list is equal`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        #expect(await owner.addBrowser(RecordingApps.app()) == .applied)
        let store = try #require(await owner.started.store)
        let number = try #require(store.removable.first)
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock { $0.wait = blocked }
        let changing = Task { await owner.listsChanged() }
        try await blocked.reached()
        let takingOff = Task { await owner.takeOffBrowser(number) }
        await letOthersRun()
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 1)
        #expect(!store.flows.givesFarEnds)
        blocked.release()
        #expect(await changing.value)
        #expect(await takingOff.value == .applied)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        _ = await owner.stop(.quit)
    }

    @Test(arguments: [true, false])
    func `a browser added during a hold clears all four tables including sums made during it`(
        quit: Bool
    ) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let store = try #require(await owner.started.store)
        // A late pull's jobs can overlap the next minute. That minute skips them and can set firstMinuteEnded
        // while the initial roll-up still runs. On this new file the day's first mark comes after that roll-up.
        try await rig.wait {
            try rig.count("SELECT count(*) FROM flow_progress WHERE retained_on IS NOT NULL") == 1
        }
        try await rig.record(1, by: owner, count: 1)
        try await rig.look(0, by: owner)
        // The look has ended the connection. Wait for the write without advancing toward the next roll-up.
        try await rig.wait {
            await owner.glanceOpens()
            return try rig.count("SELECT count(*) FROM flow WHERE end_time IS NOT NULL") == 1
        }
        let before = try rig.places()
        try #require(before.flows == 1 && before.destinations == 1 && before.contacts == 1)
        #expect(before.minutes == 0)
        rig.apps.answers.withLock { $0.catalog = false }
        #expect(await owner.listsChanged() == false)
        #expect(!store.flows.givesFarEnds)
        #expect(try rig.places() == before)
        // A second change is held inside discovery. Its addition must already be durable.
        let blocked = RecordingWait()
        defer { blocked.release() }
        rig.apps.answers.withLock {
            $0.catalog = true
            $0.wait = blocked
        }
        let change = Task { await owner.addBrowser(RecordingApps.app()) }
        try await blocked.reached()
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE ground = 0") == 1)
        #expect(try rig.places() == before)
        try await rig.look(2, by: owner)
        try await rig.look(2, by: owner, after: 920)
        try await store.metrics.pull(from: owner.parts.vitals)
        let now = try #require(owner.parts.storeTime(of: store))
        await owner.parts.runJobs(in: store, at: now)
        await owner.glanceOpens()
        #expect(await change.value == .saved)
        let held = try rig.places()
        #expect(held.flows == 1 && held.destinations == 1 && held.contacts == 1)
        #expect(held.minutes > 0)
        #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        #expect(!store.flows.givesFarEnds)
        #expect(await (try? store.flows.openConnections()) == nil)
        try await rig.wait { rig.last?.hold != nil }
        #expect(rig.last?.days == nil)
        #expect(rig.last?.attempts != nil)
        #expect(rig.last?.clearing != nil)
        #expect(rig.last?.consecutiveFailures == 0)
        try await resume(rig, owner, held, blocked, quit: quit)
    }

    private func resume(
        _ rig: RecordingRig, _ owner: LiveWiring<RealParts>,
        _ held: RecordingRig.Places, _ blocked: RecordingWait, quit: Bool
    ) async throws {
        let store = try #require(await owner.started.store)
        if quit {
            _ = await owner.stop(.quit)
            #expect(try rig.places() == held)
            #expect(try rig.count("SELECT count(*) FROM flow") == 1)
            blocked.release()
            rig.apps.answers.withLock { $0.registry = false }
            let waiting = rig.make()
            await waiting.start()
            #expect(await waiting.standing == .noLists)
            #expect(await waiting.started.store?.flows.givesFarEnds == false)
            await waiting.pullEnded()
            #expect(try rig.places() == held)
            _ = await waiting.stop(.quit)
            rig.apps.answers.withLock { $0.registry = true }
            let again = try await rig.running()
            #expect(try rig.places() == .none)
            #expect(await again.started.store?.flows.givesFarEnds == true)
            _ = await again.stop(.quit)
        } else {
            blocked.release()
            try await rig.wait { await owner.turnsUnderWay == 0 }
            await owner.pullEnded()
            try await rig.wait { store.flows.givesFarEnds }
            try await rig.advance {
                await owner.glanceOpens()
                return try rig.count("SELECT count(*) FROM flow") >= 2
            }
            #expect(try rig.places() == .none)
            try await rig.wait { rig.last?.hold == nil && rig.last?.days != nil }
            _ = await owner.stop(.quit)
        }
        #expect(try rig.places() == .none)
    }
}
