// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightStore
import Synchronization
import Testing

extension RecordingDefaultTests {
    /// The start goes on by the answer to its second question, and its first runs out before the pipeline is made: the
    /// default is then said not to be known with nothing held, since nothing looks yet.
    @Test func `a question of the start that runs out late does not keep the next silence from holding`() async throws {
        let rig = try RecordingRig()
        let first = RecordingWait(), copies = RecordingWait(), silent = RecordingWait()
        defer {
            for gate in [first, copies, silent] {
                gate.release()
            }
        }
        rig.apps.answers.withLock {
            $0.question = first
            // Five seconds of the start's thirty are over as it asks, so it gives up before its question does.
            $0.asFilesAreRead = { [time = rig.time] in time.clock.pass(.seconds(5)) }
        }
        let owner = rig.make()
        let start = Task { await owner.start() }
        try await first.reached()
        rig.apps.answers.withLock { $0.wait = copies }
        rig.time.clock.pass(.seconds(25))
        await start.value
        try await copies.reached()
        #expect(await owner.changes.defaultUnknown == false)
        rig.time.clock.pass(.seconds(5))
        try await rig.wait { await owner.changes.defaultUnknown }
        copies.release()
        try await rig.finishOpening(owner)
        try await rig.wait { await owner.firstMinuteEnded }
        let store = try #require(await owner.started.store)

        rig.apps.answers.withLock {
            $0.question = silent
            $0.named = .app(RecordingApps.app())
        }
        let minute = Task { await owner.pullEnded() }
        try await silent.reached()
        rig.time.clock.pass(.seconds(30))
        await minute.value
        #expect(await owner.changes.hold == .defaultBrowserUnknown)
        #expect(!store.flows.givesFarEnds)
        #expect(store.flows.hold != nil)
        _ = await owner.stop(.quit)
    }
}
