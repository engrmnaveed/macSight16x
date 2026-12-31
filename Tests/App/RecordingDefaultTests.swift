// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightSampling
import SightStore
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingDefaultTests {
    @Test(arguments: [false, true])
    func `a noticed default survives an overtaken reading or a quit`(quit: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let copies = RecordingWait()
        defer { copies.release() }
        rig.apps.answers.withLock {
            $0.named = .app(RecordingApps.app())
            $0.wait = copies
        }
        let check = Task { await owner.checkDefaultBrowser() }
        try await copies.reached()
        #expect(await owner.started.store?.flows.givesFarEnds == false)
        rig.apps.answers.withLock { $0.named = .notNamed }
        let running: LiveWiring<RealParts>
        if quit {
            _ = await owner.stop(.quit)
            copies.release()
            running = try await rig.running()
        } else {
            let edit = Task { await owner.addBrowser(RecordingApps.app("Other")) }
            try await rig.wait { await owner.turnsUnderWay == 2 }
            copies.release()
            #expect(await edit.value == .applied)
            running = owner
        }
        await check.value
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Reader' AND ground = 1") == 1)
        #expect(try rig.places() == .none)
        #expect(await running.started.store?.flows.givesFarEnds == true)
        _ = await running.stop(.quit)
    }

    @Test func `a noticed default is still owed after its first save fails`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app()) }
        try rig.execute("CREATE TRIGGER refuse BEFORE INSERT ON persons_browser BEGIN SELECT * FROM absent; END")
        await owner.woke()
        #expect(await owner.changes.isOwed)
        try rig.execute("DROP TRIGGER refuse")
        rig.apps.answers.withLock { $0.named = .notNamed }
        await owner.pullEnded()
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE ground = 1") == 1)
        #expect(try rig.places() == .none)
        #expect(await owner.changes.isOwed == false)
        _ = await owner.stop(.quit)
    }

    @Test(arguments: [false, true])
    func `a repeated answer leaves a slow reading in force at the next minute`(limited: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let app = RecordingApps.app()
        rig.apps.answers.withLock {
            $0.named = .app(limited ? InstalledApp(uncheckedAt: app.place, name: app.name) : app)
        }
        if limited {
            await owner.woke()
        }
        let copies = RecordingWait()
        defer { copies.release() }
        rig.apps.answers.withLock { $0.wait = copies }
        let check = Task { await owner.checkDefaultBrowser() }
        try await copies.reached()
        let change = await owner.changes.known
        rig.time.clock.pass(.seconds(30))
        await check.value
        try await rig.wait { await owner.turnsUnderWay == 0 }
        #expect(await owner.changes.isOwed)
        copies.release()
        try await rig.wait { await owner.changes.readingsUnderWay == 0 }
        let readings = rig.apps.answers.withLock { $0.readings }
        rig.time.clock.pass(.seconds(30))
        await owner.pullEnded()
        #expect(await owner.changes.known == change)
        #expect(rig.apps.answers.withLock { $0.readings } == readings)
        #expect(await owner.changes.isOwed == false)
        #expect(await owner.started.store?.flows.givesFarEnds == true)
        _ = await owner.stop(.quit)
    }

    @Test func `an answer after thirty seconds leaves writing held until a timely answer`() async throws {
        let rig = try RecordingRig()
        rig.apps.answers.withLock { $0.named = .app(RecordingApps.app("First")) }
        let owner = try await rig.running()
        let store = try #require(await owner.started.store)
        let gate = RecordingWait()
        defer { gate.release() }
        rig.apps.answers.withLock { $0.question = gate }
        let check = Task { await owner.checkDefaultBrowser() }
        try await gate.reached()
        rig.time.clock.pass(.seconds(29))
        #expect(store.flows.givesFarEnds)
        rig.time.clock.pass(.seconds(1))
        gate.release()
        await check.value
        #expect(!store.flows.givesFarEnds)
        #expect(await owner.changes.hold == .defaultBrowserUnknown)
        #expect(await owner.listsChanged() == false)
        #expect(!store.flows.givesFarEnds)
        await owner.pullEnded()
        #expect(store.flows.givesFarEnds)
        #expect(await owner.changes.hold == nil)
        _ = await owner.stop(.quit)
    }

    @Test func `a start with no timely answer looks at nothing until the next question succeeds`() async throws {
        let rig = try RecordingRig()
        let first = RecordingWait(), second = RecordingWait()
        defer {
            first.release()
            second.release()
        }
        rig.apps.answers.withLock {
            $0.question = first
            $0.named = .app(RecordingApps.app("Late"))
        }
        let owner = rig.make()
        let start = Task { await owner.start() }
        try await first.reached()
        rig.apps.answers.withLock {
            $0.question = second
            $0.named = .notNamed
        }
        rig.time.clock.pass(.seconds(30))
        await start.value
        try await second.reached()
        #expect(await owner.standing == .noLists)
        #expect(rig.reads.starts.withLock { $0 } == 0)
        #expect(try rig.count("SELECT count(*) FROM flow_run") == 0)
        second.release()
        try await rig.finishOpening(owner)
        first.release()
        try await rig.wait { await owner.questions == 0 }
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        _ = await owner.stop(.quit)
    }

    @Test func `a missing answer during a retry invalidates an earlier reading`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let store = try #require(await owner.started.store)
        let copies = RecordingWait(), question = RecordingWait()
        defer {
            copies.release()
            question.release()
        }
        rig.apps.answers.withLock { $0.wait = copies }
        let first = Task { await owner.listsChanged() }
        try await copies.reached()
        rig.time.clock.pass(.seconds(30))
        #expect(await first.value == false)
        try await rig.wait { await owner.turnsUnderWay == 0 }
        rig.apps.answers.withLock { $0.question = question }
        let retry = Task { await owner.makeOwedChanges() }
        try await question.reached()
        copies.release()
        try await rig.wait { await owner.changes.readingsUnderWay == 1 }
        rig.time.clock.pass(.seconds(30))
        await retry.value
        try await rig.wait { await owner.changes.readingsUnderWay == 0 }
        #expect(await owner.changes.hold == .defaultBrowserUnknown)
        #expect(!store.flows.givesFarEnds)
        await owner.pullEnded()
        #expect(store.flows.givesFarEnds)
        _ = await owner.stop(.quit)
    }

    @Test func `three unanswered questions leave no room until a return lets a fresh question through`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let store = try #require(await owner.started.store)
        let before = rig.apps.answers.withLock { $0.checked.count }
        let late = [RecordingWait(), RecordingWait(), RecordingWait()]
        let next = RecordingWait()
        defer {
            for gate in late {
                gate.release()
            }
            next.release()
        }
        for gate in late {
            rig.apps.answers.withLock {
                $0.question = gate
                $0.named = .app(RecordingApps.app("Late"))
            }
            let minute = Task { await owner.pullEnded() }
            try await gate.reached()
            rig.time.clock.pass(.seconds(30))
            await minute.value
            #expect(!store.flows.givesFarEnds)
            try await rig.wait { rig.last?.hold == .defaultBrowserUnknown }
            #expect(rig.last?.days == nil)
            rig.time.clock.pass(.seconds(30))
        }
        rig.apps.answers.withLock { $0.named = .notNamed }
        await owner.pullEnded()
        try #require(rig.apps.answers.withLock { $0.checked.count } == before + 3)
        #expect(!store.flows.givesFarEnds)
        try await rig.look(1, by: owner, after: 5)
        await owner.glanceOpens()
        #expect(try rig.count("SELECT count(*) FROM flow") == 0)
        rig.apps.answers.withLock {
            $0.question = next
            $0.named = .app(RecordingApps.app())
        }
        late[1].release()
        try await next.reached()
        #expect(!store.flows.givesFarEnds)
        next.release()
        try await rig.advance { store.flows.givesFarEnds }
        late[0].release()
        late[2].release()
        try await rig.wait { await owner.questions == 0 }
        #expect(rig.apps.answers.withLock { $0.checked.count } == before + 4)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Late'") == 0)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Reader'") == 1)
        #expect(try rig.places() == .none)
        _ = await owner.stop(.quit)
    }
}
