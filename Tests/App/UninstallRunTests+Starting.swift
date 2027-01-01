// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

extension UninstallRunTests {
    @Test func `keeping the record waits for the database and the runs to open`() async throws {
        try await keepDuringStart(holdingLists: false)
    }

    @Test func `keeping the record waits for the initial lists even with the store already open`() async throws {
        try await keepDuringStart(holdingLists: true)
    }

    private func keepDuringStart(holdingLists: Bool) async throws {
        let rig = try RecordingRig()
        let held = RecordingWait()
        defer { held.release() }
        let owner = rig.make { parts in
            if holdingLists {
                rig.apps.answers.withLock { $0.wait = held }
            } else {
                parts.open = { file in
                    await held.wait()
                    return try await SightDatabase.open(at: file)
                }
            }
        }
        let start = Task { await owner.start() }
        try await held.reached()
        #expect(await (owner.started.store != nil) == holdingLists)
        let parts = try await Example().make(owner)
        let model = try await answer(parts, keep: true)
        try await waitForInquiry(model, on: rig.time.clock)
        #expect(model.state == .preparing(nil))
        held.release()
        try await rig.wait { @Sendable in await owner.standing != .starting }
        try await rig.advance { @Sendable in await owner.standing != .opening }
        await start.value
        rig.time.clock.pass(.milliseconds(50))
        #expect(try await end(model) == .finished(app: .inTrash, record: .kept, leftovers: []))
        #expect(FileManager.default.fileExists(atPath: rig.file.path))
        _ = await owner.stop(.quit)
    }

    /// Leave the input held until the inquiry actually waits, or gives its answer too soon.
    func waitForInquiry(_ model: Uninstaller, on clock: ScriptedClock) async throws {
        while !clock.isWaiting(until: clock.now + .milliseconds(50)) {
            if case .ended = model.state {
                return
            }
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}
