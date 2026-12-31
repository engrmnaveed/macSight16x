// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightPresentation
import SightSampling
import SightStore
import SightVitals
import Synchronization
import Testing

@Suite(.timeLimit(.minutes(5)))
struct RecordingStartTests {
    private func historyClosed(_ owner: LiveWiring<RealParts>) -> Bool {
        if case .closed = owner.parts.history.current.state {
            return true
        }
        return false
    }

    @MainActor @Test func `a demo refuses even to assemble the parts`() {
        let vitals = VitalsSampler(sources: [], clock: ContinuousClock())
        let wiring = VitalsWiring(
            demo: DemoVitalsInput(provider: vitals, now: { Date(timeIntervalSince1970: 0) }),
            makeLiveSources: {
                Issue.record("Live sources in a demo")
                return []
            }, makeLiveProcesses: {
                Issue.record("Live process readings in a demo")
                return nil
            }, storeSession: { _, _ in Issue.record("Live history in a demo") }
        )
        let made = RealParts.forLive(wiring) {
            Issue.record("Assembling a live sampler in a demo")
            return nil
        }
        #expect(made == nil)
    }

    @Test func `a second copy never reaches the opener even while the first is opening`() async throws {
        let rig = try RecordingRig()
        let blocked = RecordingWait()
        defer { blocked.release() }
        let first = rig.make { parts in
            parts.open = { file in
                await blocked.wait()
                return try await SightDatabase.open(at: file)
            }
        }
        let start = Task { await first.start() }
        try await blocked.reached()
        let second = rig.make { parts in
            parts.open = { _ in
                Issue.record("Second copy opened the store")
                throw StoreError.cannotOpen
            }
        }
        await second.start()
        #expect(await second.standing == .secondCopy)
        #expect(historyClosed(second))
        #expect(!FileManager.default.fileExists(atPath: rig.file.path(percentEncoded: false)))
        #expect(await second.stop(.quit) == .ended(isRebuildOwed: nil))
        let stop = Task { await first.stop(.quit) }
        try await rig.wait { await first.standing == .over }
        blocked.release()
        await start.value
        #expect(await stop.value == .ended(isRebuildOwed: nil))
        #expect(historyClosed(first))
        #expect(rig.reads.starts.withLock { $0 } == 0)
        #expect(try rig.count("SELECT count(*) FROM flow_run") == 0)
        #expect(try OpenCopy(beside: rig.file).mayRecord)
    }

    @Test(arguments: [StoreError.cannotOpen, .newerSchema, .failedIntegrityCheck, .writeFailed])
    func `the pages can tell a missing place from a newer or damaged record`(_ failure: StoreError) async throws {
        let rig = try RecordingRig()
        if failure == .newerSchema || failure == .writeFailed {
            let store = try await SightDatabase.open(at: rig.file)
            try #require(store.close())
            if failure == .writeFailed {
                // Reapplying a migration to existing tables fails. The pool must still close.
                try rig.execute("DELETE FROM grdb_migrations")
            } else {
                try rig.execute("INSERT INTO grdb_migrations(identifier) VALUES ('later')")
            }
        } else if failure == .failedIntegrityCheck {
            try Data(repeating: 47, count: 8192).write(to: rig.file)
        }
        let owner = rig.make { parts in
            if failure == .cannotOpen {
                parts.location = { throw StoreError.cannotOpen }
            }
        }
        await owner.start()
        try await rig.wait { rig.last?.standing == .storeNotOpen }
        #expect(rig.last?.failure == failure)
        #expect(historyClosed(owner))
        #expect(rig.last?.days == nil)
        #expect(rig.apps.answers.withLock { $0.checked.isEmpty })
        #expect(rig.reads.starts.withLock { $0 } == 0)
        #expect(await owner.stop(.quit) == .ended(isRebuildOwed: nil))
    }

    @Test func `a change during opening is held and in force before recording`() async throws {
        let rig = try RecordingRig()
        let opening = RecordingWait()
        defer { opening.release() }
        let owner = rig.make { parts in
            parts.open = { url in
                await opening.wait()
                return try await SightDatabase.open(at: url)
            }
        }
        let start = Task { await owner.start() }
        try await opening.reached()
        let change = Task { await owner.listsChanged() }
        try await rig.wait { await owner.changes.isOwed }
        let copies = RecordingWait()
        defer { copies.release() }
        rig.apps.answers.withLock { $0.wait = copies }
        opening.release()
        try await copies.reached()
        let store = try #require(await owner.started.store)
        try #require(store.flows.hold != nil)
        copies.release()
        try await rig.finishOpening(owner)
        await start.value
        #expect(await change.value)
        #expect(store.flows.givesFarEnds)
        _ = await owner.stop(.quit)
    }

    @Test func `a failed opening that could not close refuses removal`() async throws {
        let rig = try RecordingRig()
        let owner = rig.make { $0.open = { _ in throw LiveCloseFailure() } }
        await owner.start()
        #expect(await owner.standing == .storeNotOpen)
        #expect(await owner.stop(.uninstallDeletingRecord) == .databaseStaysOpen)
    }

    @Test(arguments: [true, false])
    func `the first catalog and the registry must both pass before one look or one run`(catalog: Bool) async throws {
        let rig = try RecordingRig()
        rig.apps.answers.withLock {
            $0.catalog = catalog
            $0.registry = !catalog
        }
        let owner = rig.make()
        await owner.start()
        #expect(await owner.standing == .noLists)
        let store = try #require(await owner.started.store)
        #expect(!store.flows.givesFarEnds)
        #expect(owner.parts.history.current.generation == 1)
        #expect(rig.reads.starts.withLock { $0 } == 0)
        #expect(try rig.count("SELECT count(*) FROM flow_run") == 0)
        #expect(try rig.places() == .none)
        #expect(try await store.persons.ownListUsed() == nil)
        // Let the first automatic pull finish its own try before the next minute's question.
        try await rig.wait { rig.apps.answers.withLock { $0.readings >= 2 } }
        await owner.steps?.value
        rig.apps.answers.withLock {
            $0.catalog = true
            $0.registry = true
        }
        let retry = Task { await owner.pullEnded() }
        try await rig.finishOpening(owner)
        await retry.value
        #expect(try await store.persons.ownListUsed() != nil)
        #expect(store.flows.givesFarEnds)
        #expect(rig.reads.starts.withLock { $0 } == 1)
        try await rig.look(0, by: owner)
        try await rig.wait {
            await owner.tellPages()
            return rig.last?.firstPassEnded == true
        }
        #expect(rig.last?.answersKnown == true)
        #expect(rig.last?.sampler?.signingPaused == false)
        #expect(rig.last?.sampler?.isOn == true)
        #expect(rig.last?.days != nil)
        #expect(await owner.stop(.quit) == .ended(isRebuildOwed: false))
        #expect(store.flows.database.isClosed)
    }

    @Test func `a start times out with no list and stops without either reading coming back`() async throws {
        let rig = try RecordingRig()
        let first = RecordingWait(), second = RecordingWait()
        defer {
            first.release()
            second.release()
        }
        rig.apps.answers.withLock {
            $0.named = .app(RecordingApps.app())
            $0.wait = first
        }
        let owner = rig.make()
        let start = Task { await owner.start() }
        try await first.reached()
        rig.apps.answers.withLock { $0.wait = second }
        rig.time.clock.pass(.seconds(30))
        await start.value
        try await second.reached()
        #expect(await owner.standing == .noLists)
        #expect(try rig.count("SELECT count(*) FROM persons_browser") == 0)
        #expect(await owner.stop(.quit) == .ended(isRebuildOwed: nil))
        first.release()
        second.release()
        await owner.start()
        #expect(await owner.standing == .over)
        #expect(rig.reads.starts.withLock { $0 } == 0)
        #expect(try rig.places() == .none)
    }
}
