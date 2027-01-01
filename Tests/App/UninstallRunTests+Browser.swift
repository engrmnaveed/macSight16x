// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

extension UninstallRunTests {
    @Test func `a default check held past the deadline cannot leave recording running`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        let login = RecordingWait(), question = RecordingWait()
        defer {
            login.release()
            question.release()
        }
        let example = Example()
        await example.login.hold(login)
        let parts = try await example.make(owner)
        let model = try await answer(parts, keep: true)
        try await login.reached()
        rig.apps.answers.withLock { $0.question = question }
        let routine = Task { await owner.checkDefaultBrowser() }
        try await question.reached()
        login.release()
        let clock = rig.time.clock
        try await waitForInquiry(model, on: clock)
        clock.pass(.seconds(10))
        #expect(try await end(model) == .didNotStop(loginItemLeftOff: false))
        // The outer wait can expire first. The owner must stop instead of beginning another wait.
        while await owner.standing != .over, !clock.isWaiting(until: clock.now + .milliseconds(50)) {
            try Task.checkCancellation()
            await Task.yield()
        }
        #expect(await owner.standing == .over)
        #expect(await example.login.isOn)
        #expect(example.trash.calls.withLock { $0.isEmpty })
        #expect(FileManager.default.fileExists(atPath: example.cache.path))
        #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        #expect(try !OpenCopy(beside: rig.file).mayRecord)
        question.release()
        await routine.value
        clock.pass(.milliseconds(50))
        _ = await owner.stop(.quit)
    }

    @Test func `a newly chosen default browser leaves no addresses in a kept record`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        try await rig.record(1, by: owner, count: 1)
        #expect(try rig.places().flows == 1)
        #expect(try rig.places().contacts == 1)
        let before = rig.apps.answers.withLock { answers in
            answers.named = .app(RecordingApps.app())
            return answers.checked.count
        }
        let parts = try await Example().make(owner)
        let model = try await answer(parts, keep: true)
        #expect(try await end(model) == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(rig.apps.answers.withLock { $0.checked.count } == before + 1)
        #expect(try rig.count("SELECT count(*) FROM persons_browser WHERE name = 'Reader' AND ground = 1") == 1)
        #expect(try rig.count("SELECT count(*) FROM flow") == 1)
        #expect(try rig.places() == .none)
    }

    @Test(arguments: [false, true])
    func `a routine default check can finish before either Keep decision`(atStop: Bool) async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let login = RecordingWait(), question = RecordingWait()
        defer {
            login.release()
            question.release()
        }
        let example = Example()
        let parts = try await example.make(owner)
        await example.login.hold(login)
        let early = atStop ? try await answer(parts, keep: true) : nil
        if atStop {
            try await login.reached()
        }
        rig.apps.answers.withLock { $0.question = question }
        let routine = Task { await owner.checkDefaultBrowser() }
        try await question.reached()
        login.release()
        let model = if let early {
            early
        } else {
            try await answer(parts, keep: true)
        }
        try await waitForInquiry(model, on: rig.time.clock)
        #expect(model.state == (atStop ? .removing : .preparing(nil)))
        question.release()
        await routine.value
        rig.time.clock.pass(.milliseconds(50))
        #expect(try await end(model) == .finished(app: .inTrash, record: .kept, leftovers: []))
        _ = await owner.stop(.quit)
    }

    @Test func `cancelling leaves a held default question to the recording owner`() async throws {
        let rig = try RecordingRig()
        let owner = try await rig.running()
        let question = RecordingWait()
        defer { question.release() }
        rig.apps.answers.withLock { $0.question = question }
        let example = Example()
        let parts = try await example.make(owner)
        let model = try await answer(parts, keep: true)
        while await !owner.checking {
            if case .ended = model.state {
                Issue.record("The browser was never checked")
                return
            }
            try Task.checkCancellation()
            await Task.yield()
        }
        try await question.reached()
        model.cancel()
        while model.state != .idle {
            try Task.checkCancellation()
            await Task.yield()
        }
        #expect(await owner.checking)
        #expect(await example.login.isOn)
        question.release()
        try await rig.wait { @Sendable in await !owner.checking }
        #expect(await owner.standing == .recording)
        _ = await owner.stop(.quit)
    }
}
