// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

extension UninstallRunTests {
    enum WhileWriting: CaseIterable {
        case timely, late, secondCopy
    }

    @Test(arguments: WhileWriting.allCases)
    func `a quit joins the held writer and a late close never authorizes removal`(ending: WhileWriting) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let example = Example()
        let parts = try await example.make(owner)
        let store = try #require(await owner.started.store)
        try await rig.record(1, by: owner, count: 1)
        let pause = RecordingWait()
        defer { pause.release() }
        let writer = Task.detached { try await rig.whileWriterIsBusy { await pause.wait() } }
        try await pause.reached()
        let clock = rig.time.clock
        try await rig.look(2, by: owner)
        try await wait { clock.isWaiting(until: clock.now + .milliseconds(400)) }
        clock.pass(.milliseconds(400))
        let flush = Task { await owner.glanceOpens() }
        try await wait { clock.isWaiting(until: clock.now + .seconds(1)) }
        let model = try await answer(parts, keep: false)
        try await wait { await owner.standing == .over }
        let quit = Task { await owner.stop(.quit) }
        try await wait { clock.isWaiting(until: clock.now + .seconds(2)) }
        clock.pass(.seconds(2))
        #expect(await quit.value == .outOfTime)
        #expect(example.events == ["pending", "meter", "close", "item", "vitals"])
        #expect(!store.flows.database.isClosed)
        let other = ending == .secondCopy ? try OpenCopy(beside: rig.file) : nil
        defer { withExtendedLifetime(other) {} }
        if ending == .late {
            clock.pass(.seconds(8))
            #expect(try await end(model) == .didNotStop(loginItemLeftOff: false))
            #expect(await example.login.isOn)
        }
        pause.release()
        try await writer.value
        await flush.value
        _ = await owner.stop(.quit)
        #expect(store.flows.database.isClosed)
        if ending == .secondCopy {
            #expect(try await end(model) == .anotherCopyOpened(loginItemLeftOff: false))
            #expect(await example.login.isOn)
        }
        if ending != .timely {
            #expect(try rig.count("SELECT count(*) FROM flow") == 2)
            #expect(await parts.deleteRecord() == .failed)
            #expect(await parts.stopEverything(keepsRecord: false, within: .seconds(10)) == .notStopped)
            #expect(example.events == ["pending", "meter", "close", "item", "vitals"])
            #expect(try !OpenCopy(beside: rig.file).mayRecord)
            #expect(example.trash.calls.withLock { $0.isEmpty })
        } else {
            #expect(try await end(model) == .finished(app: .inTrash, record: .deleted, leftovers: []))
        }
    }

    private func wait(_ condition: () async -> Bool) async throws {
        while await !condition() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    enum ReaderStop: CaseIterable {
        case timely, late, refused
    }

    @Test(arguments: ReaderStop.allCases)
    func `one deadline also covers a reader still ending after database close`(reader: ReaderStop) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let example = Example()
        let parts = try await example.make(owner)
        let store = try #require(await owner.started.store)
        let pause = RecordingWait()
        defer { pause.release() }
        example.vitals = pause
        example.vitalsStopped = reader != .refused
        rig.time.watchedDeadline.withLock { $0 = (rig.time.clock.now + .seconds(10), 0) }
        let model = try await answer(parts, keep: reader == .timely)
        try await pause.reached()
        try await wait { await owner.started.store == nil }
        #expect(store.flows.database.isClosed)
        if reader == .late {
            // Let the owner's stop and the wait for it finish. The third request for the deadline is for vitals.
            try await wait {
                if case .ended = model.state {
                    return true
                }
                return rig.time.watchedDeadline.withLock { $0?.requests == 3 }
            }
            rig.time.clock.pass(.seconds(10))
        } else {
            rig.time.clock.pass(.milliseconds(9999))
            pause.release()
        }
        if reader == .timely {
            #expect(try await end(model) == .finished(app: .inTrash, record: .kept, leftovers: []))
        } else {
            #expect(try await end(model) == .didNotStop(loginItemLeftOff: false))
            #expect(example.events == ["pending", "meter", "close", "item", "vitals"])
            #expect(await parts.deleteRecord() == .failed)
            #expect(FileManager.default.fileExists(atPath: rig.file.path))
            #expect(FileManager.default.fileExists(atPath: example.cache.path))
            #expect(example.trash.calls.withLock { $0.isEmpty })
            #expect(await example.login.isOn)
        }
    }

    enum During: CaseIterable {
        case update, confirmedChange, login, vitals
    }

    @Test(arguments: During.allCases, [true, false])
    func `another copy arriving while we wait protects both choices`(during: During, keep: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let example = Example()
        let pause = RecordingWait()
        defer { pause.release() }
        let updater = PlayedUpdater()
        let updates = try AppUpdates.played(by: updater, showWindow: {})
        switch during {
        case .update:
            updates.handle(.launched)
            updates.handle(.pressedUpdate)
            let release = try #require(UpdateRelease(version: "1.1.0", build: "4"))
            let offer = UpdateOffer(release: release, notes: UpdateNotes(ObservedString("Changes")), isReady: true)
            updater.report(.found(offer, date: Date(timeIntervalSinceReferenceDate: 0)))
            example.updates = updates
        case .confirmedChange: example.pending = Task { await pause.wait() }
        case .login: await example.login.hold(pause)
        case .vitals: example.vitals = pause
        }
        let parts = try await example.make(owner)
        let model = try await answer(parts, keep: keep)
        if during == .update {
            try await wait { updater.calls.last == "abandon" }
        } else if during == .confirmedChange {
            try await wait { example.events == ["pending"] }
        } else {
            try await pause.reached()
        }
        let other = try OpenCopy(beside: rig.file)
        defer { withExtendedLifetime(other) {} }
        if during == .update {
            updater.report(.ended)
        }
        pause.release()
        let stopped = during == .login || during == .vitals
        let result = try await end(model)
        #expect(result == (stopped ? .anotherCopyOpened(loginItemLeftOff: false) : .anotherCopyOpen))
        #expect(await example.login.isOn)
        #expect(example.trash.calls.withLock { $0.isEmpty })
        #expect(FileManager.default.fileExists(atPath: example.cache.path))
        #expect(FileManager.default.fileExists(atPath: rig.file.path))
        _ = await owner.stop(.quit)
    }

    @Test func `payment can be left behind a writer and a second copy is still detected`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let parts = try await Example().make(owner)
        try rig.execute("INSERT INTO program_answer_debt VALUES (1)")
        let pause = RecordingWait()
        defer { pause.release() }
        let writer = Task.detached { try await rig.whileWriterIsBusy { await pause.wait() } }
        try await pause.reached()
        let before = await owner.noting
        let payment = Task { await parts.finishEarlierDeletion() }
        try await wait { await owner.noting != before }
        let other = try OpenCopy(beside: rig.file)
        defer { withExtendedLifetime(other) {} }
        payment.cancel()
        #expect(await !payment.value)
        #expect(parts.isAnotherCopyOpen())
        #expect(try rig.count("SELECT count(*) FROM program_answer_debt") == 1)
        pause.release()
        try await writer.value
        await owner.noting?.value
        #expect(await parts.isEarlierDeletionOwed() == .known(false))
        _ = await owner.stop(.quit)
    }

    @Test func `opening and a confirmed deletion wait cancellably`() async throws {
        let rig = try RecordingRig()
        let pause = RecordingWait()
        defer { pause.release() }
        let owner = rig.make { parts in
            parts.open = { file in
                await pause.wait()
                return try await SightDatabase.open(at: file)
            }
        }
        let start = Task { await owner.start() }
        try await pause.reached()
        let example = Example()
        let parts = try await example.make(owner)
        let model = try await answer(parts, keep: true)
        try await wait { example.events == ["pending"] }
        model.cancel()
        try await wait { model.state == .idle }
        let check = Task { await parts.isEarlierDeletionOwed() }
        do {
            let second = try OpenCopy(beside: rig.file)
            withExtendedLifetime(second) { #expect(parts.isAnotherCopyOpen()) }
        }
        pause.release()
        try await rig.finishStarting(owner, start)
        rig.time.clock.pass(.milliseconds(50))
        #expect(await check.value == .known(false))
        let confirmed = RecordingWait()
        defer { confirmed.release() }
        example.pending = Task { await confirmed.wait() }
        let next = try await answer(parts, keep: true)
        try await wait { example.events.count == 2 }
        next.cancel()
        try await wait { next.state == .idle }
        #expect(await example.login.isOn)
        #expect(await owner.standing == .recording)
        _ = await owner.stop(.quit)
    }
}
